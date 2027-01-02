import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/admissions/data/admissions_api_client.dart';
import 'package:school_management_app/src/admissions/presentation/admissions_screen.dart';
import 'package:school_management_app/src/admissions/presentation/imported_families.dart';
import 'package:school_management_app/src/admissions/presentation/student_import_checks.dart';
import 'package:school_management_app/src/admissions/presentation/student_onboarding.dart';

http.Response json(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json'},
);

void setupScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1180, 930);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  const picker = MethodChannel('miguelruivo.flutter.plugins.filepicker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    picker,
    (_) async => [
      {
        'name': 'Maple.xlsx',
        'size': 3,
        'bytes': Uint8List.fromList([1, 2, 3]),
      },
    ],
  );
  addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
}

Future<void> tap(WidgetTester tester, String label) async {
  final control = find.text(label).last;
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

Future<void> showPage(WidgetTester tester, MockClientHandler send) async {
  setupScreen(tester);
  final api = AdmissionsApiClient(
    accessToken: 'test',
    client: MockClient((request) async {
      if (request.url.path.endsWith('/setup')) {
        return json({
          'school': 'Maple Academy',
          'term': 'Third Term',
          'year': '2026-2027',
        });
      }
      if (request.method == 'GET' && request.url.path.endsWith('/batches')) {
        return json([]);
      }
      return send(request);
    }),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: StudentOnboarding(api: api, school: 'SCH-1'),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> row(
  int n, {
  List<Map<String, dynamic>> issues = const [],
  bool changed = false,
}) => {
  'row': n + 3,
  'status': issues.isEmpty ? 'EXISTING' : 'ERROR',
  'values': [
    'MAP-$n',
    'Ama$n',
    '',
    'Addo',
    '2015-01-02',
    'Female',
    'Basic 1',
    'Section 1',
    'G-$n',
    'Aba',
    'Addo',
    'Mother',
    '0200000001',
    '',
    '0',
  ],
  'issues': issues,
  'changes': [
    if (changed) {'field': 'First name', 'current': 'Ama', 'proposed': 'Ama$n'},
  ],
};
Map<String, dynamic> plan(
  List<Map<String, dynamic>> rows, {
  int revision = 1,
}) => {
  'version': 'v$revision',
  'batches': [
    {
      'id': 'f',
      'fileName': 'Maple.xlsx',
      'balanceDate': '2027-01-01',
      'revision': revision,
      'imported': 0,
      'rows': rows,
    },
  ],
};

const initial = {'batches': [], 'version': ''};
const checkpoint = {'validationPassed': true, 'id': 'f', 'revision': 1};

void main() {
  testWidgets(
    'confirmation counts only the new student among five exact matches',
    (tester) async {
      final draft = plan([
        for (var n = 1; n <= 5; n++) row(n),
        {...row(6), 'status': 'READY'},
      ]);
      (draft['batches'] as List).single.addAll(<String, Object>{
        'households': 1,
        'balance': 75,
      });
      await showPage(tester, (req) async => json(draft));
      await tap(tester, 'Confirm import');
      expect(find.text('1 student will be imported.'), findsOneWidget);
      expect(find.textContaining('remain unchanged'), findsNothing);
      expect(find.textContaining('will be replaced'), findsNothing);
      await tap(tester, 'Back');
      expect(find.text('Ready (1)'), findsOneWidget);
      expect(find.text('Already exists (5)'), findsOneWidget);
    },
  );

  testWidgets(
    'the error count opens cell details without running a duplicate check',
    (tester) async {
      var reads = 0;
      await showPage(tester, (req) async {
        if (req.method == 'POST') {
          return json(
            plan([
              row(
                5,
                issues: [
                  {'column': 4, 'message': 'Check the birth date.'},
                ],
              ),
            ]),
          );
        }
        if (req.method == 'GET') reads++;
        return json(initial);
      });
      await tap(tester, 'Choose file');
      expect(find.text('Skipped until validation passes'), findsOneWidget);
      expect(find.textContaining('Check the birth date.'), findsNothing);
      expect(find.text('View errors'), findsOneWidget);
      await tap(tester, '1 error found');
      expect(reads, 1);
      expect(find.text('Duplicate check'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('E8  Check the birth date.'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Ama5 Addo'), findsOneWidget);
      expect(find.text('Upload corrected file'), findsOneWidget);
      expect(find.text('Confirm import'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('View errors'), findsOneWidget);
      await tap(tester, 'View errors');
      expect(find.text('E8  Check the birth date.'), findsOneWidget);
      expect(reads, 1);
      await tap(tester, 'Cancel import');
      expect(find.text('Cancel import?'), findsOneWidget);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).content,
        isNull,
      );
      await tap(tester, 'Back');
      expect(find.text('E8  Check the birth date.'), findsOneWidget);
      await tap(tester, 'Cancel import');
      await tap(tester, 'Cancel import');
      expect(find.text('Choose file'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'error details are searchable and paginated on a narrow display',
    (tester) async {
      await showPage(tester, (req) async {
        if (req.method == 'GET') return json(initial);
        return json(
          plan([
            for (var i = 1; i <= 26; i++)
              row(
                i,
                issues: [
                  {'column': 4, 'message': 'Check the birth date.'},
                ],
              ),
          ]),
        );
      });
      tester.view.physicalSize = const Size(390, 760);
      await tester.pumpAndSettle();
      await tap(tester, 'Choose file');
      await tap(tester, '26 errors found');
      expect(find.text('1–25 of 26'), findsOneWidget);
      await tap(tester, 'Next');
      expect(find.text('E29  Check the birth date.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'MAP-12');
      await tester.pumpAndSettle();
      expect(find.text('E15  Check the birth date.'), findsOneWidget);
      expect(find.text('E29  Check the birth date.'), findsNothing);
      await tester.tap(find.byTooltip('Close error details'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('View errors'), findsOneWidget);
    },
  );

  testWidgets(
    'validation stops before matching, then the corrected upload runs both live steps',
    (tester) async {
      final validation = Completer<http.Response>(),
          matching = Completer<http.Response>();
      var reads = 0;
      await showPage(tester, (request) async {
        if (request.url.path.endsWith('/plan')) {
          if (++reads == 1) return json(initial);
          return matching.future;
        }
        expect(request.method, 'POST');
        expect(
          utf8.decode(request.bodyBytes, allowMalformed: true),
          contains('name="validateFirst"'),
        );
        if (request.url.path.endsWith('/batches/f/replace')) {
          return validation.future;
        }
        return json(
          plan([
            row(
              1,
              issues: [
                {'column': 1, 'message': 'Remove extra spaces.'},
                {'column': 4, 'message': 'Check the birth date.'},
              ],
            ),
            row(
              2,
              issues: [
                {'column': 12, 'message': 'Check the phone.'},
                {'column': 14, 'message': 'Check the balance.'},
              ],
            ),
          ], revision: 0),
        );
      });
      await tap(tester, 'Choose file');
      expect(find.text('Errors detected'), findsOneWidget);
      expect(find.text('4 errors found'), findsOneWidget);
      expect(find.textContaining('Remove extra spaces.'), findsNothing);
      expect(find.textContaining('Check the phone.'), findsNothing);
      expect(find.textContaining('And 1 more'), findsNothing);
      expect(find.text('Skipped until validation passes'), findsOneWidget);
      expect(find.byType(StudentImportWarning), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(reads, 1);
      await tap(tester, 'View errors');
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.textContaining('B4  Remove extra spaces.'), findsOneWidget);
      expect(find.textContaining('E4  Check the birth date.'), findsOneWidget);
      expect(find.textContaining('M5  Check the phone.'), findsOneWidget);
      expect(find.textContaining('O5  Check the balance.'), findsOneWidget);
      expect(find.text('Confirm import'), findsNothing);
      await tester.tap(find.text('Upload corrected file'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Waiting for validation'), findsOneWidget);
      expect(reads, 1);
      validation.complete(json(checkpoint));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Validation passed'), findsOneWidget);
      expect(
        find.textContaining('Comparing admission numbers'),
        findsOneWidget,
      );
      expect(reads, 2);
      matching.complete(
        json(plan([for (int n = 1; n <= 10; n++) row(n, changed: n > 7)])),
      );
      await tester.pumpAndSettle();
      expect(find.text('Existing students found'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      final warning = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(StudentImportWarning),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(
        (warning.decoration as BoxDecoration).color,
        const Color(0xfffff5d9),
      );
      expect(find.text('7 exact matches'), findsOneWidget);
      expect(find.text('MAP-1, MAP-2, MAP-3 +4 more'), findsOneWidget);
      expect(find.text('3 with changes'), findsOneWidget);
      expect(find.text('MAP-8, MAP-9, MAP-10'), findsOneWidget);
      await tap(tester, 'Review students');
      expect(find.text('Changes found (3)'), findsOneWidget);
      await tap(tester, 'Exact matches (7)');
      expect(find.text('Already exists (exact match)'), findsNWidgets(7));
      expect(find.text('Already exists (changes detected)'), findsNothing);
      await tap(tester, 'Changes found (3)');
      expect(find.text('Already exists (changes detected)'), findsNWidgets(3));
      expect(find.text('Replace existing'), findsOneWidget);
    },
  );

  testWidgets('200 matches preview three IDs and keep all rows searchable', (
    tester,
  ) async {
    var reads = 0;
    await showPage(tester, (req) async {
      if (req.method == 'POST') return json(checkpoint);
      return json(
        ++reads == 1 ? initial : plan([for (var n = 1; n <= 200; n++) row(n)]),
      );
    });
    await tap(tester, 'Choose file');
    expect(find.text('200 exact matches'), findsOneWidget);
    expect(find.text('MAP-1, MAP-2, MAP-3 +197 more'), findsOneWidget);
    await tap(tester, 'View matches');
    expect(find.text('1–25 of 200'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'MAP-200');
    await tester.pumpAndSettle();
    expect(find.text('Ama200 Addo\nMAP-200'), findsOneWidget);
  });

  testWidgets('changed records have their own preview count', (tester) async {
    var reads = 0;
    await showPage(tester, (req) async {
      if (req.method == 'POST') return json(checkpoint);
      return json(
        ++reads == 1
            ? initial
            : plan([for (var n = 1; n <= 6; n++) row(n, changed: n > 2)]),
      );
    });
    await tap(tester, 'Choose file');
    expect(find.text('MAP-1, MAP-2'), findsOneWidget);
    expect(find.text('MAP-3, MAP-4, MAP-5 +1 more'), findsOneWidget);
  });

  testWidgets(
    'discarding exact matches is explicit and only deletes the draft',
    (tester) async {
      var reads = 0, deleted = false;
      await showPage(tester, (req) async {
        if (req.method == 'POST') return json(checkpoint);
        if (req.method == 'DELETE') {
          expect(req.url.path, endsWith('batches/f'));
          expect(jsonDecode(req.body), {'version': 'v1'});
          deleted = true;
          return json(initial);
        }
        return json(++reads == 1 ? initial : plan([row(1), row(2)]));
      });
      await tap(tester, 'Choose file');
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.text('2 exact matches'), findsOneWidget);
      expect(find.text('View matches'), findsOneWidget);
      expect(deleted, isFalse);
      await tap(tester, 'Cancel import');
      expect(deleted, isTrue);
      expect(find.text('Choose file'), findsOneWidget);
    },
  );

  testWidgets('one existing student warns even alongside new students', (
    tester,
  ) async {
    var reads = 0;
    await showPage(tester, (req) async {
      if (req.method == 'POST') return json(checkpoint);
      return json(
        ++reads == 1
            ? initial
            : plan([
                row(1),
                {...row(2), 'status': 'READY'},
              ]),
      );
    });
    await tap(tester, 'Choose file');
    expect(
      find.descendant(
        of: find.byType(StudentImportWarning),
        matching: find.text('1 of 2 already in SMA'),
      ),
      findsOneWidget,
    );
    expect(find.text('1 new · Ready to import'), findsOneWidget);
  });

  testWidgets('all new students keep two green checks and no warning', (
    tester,
  ) async {
    var reads = 0;
    await showPage(tester, (req) async {
      if (req.method == 'POST') return json(checkpoint);
      return json(
        ++reads == 1
            ? initial
            : plan([
                {...row(1), 'status': 'READY'},
              ]),
      );
    });
    await tap(tester, 'Choose file');
    expect(find.text('No existing students found'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
    expect(find.byType(StudentImportWarning), findsNothing);
  });

  testWidgets(
    '24 rows with six originals show 18 extra copies and skip the SMA check',
    (tester) async {
      var reads = 0;
      final result = plan([
        for (var i = 0; i < 24; i++)
          {
            ...row(
              i % 6 + 1,
              issues: [
                if (i >= 6)
                  {
                    'category': 'DUPLICATE',
                    'column': 0,
                    'message':
                        'Duplicate of row ${i % 6 + 4}. Keep only one copy.',
                    'duplicateOf': i % 6 + 4,
                  },
              ],
            ),
            'row': i + 4,
            'status': i < 6 ? 'UNCHECKED' : 'ERROR',
          },
      ]);
      await showPage(tester, (req) async {
        if (req.method == 'POST') return json(result);
        reads++;
        return json(initial);
      });
      await tap(tester, 'Choose file');
      expect(reads, 1);
      expect(find.text('Validation passed'), findsNothing);
      expect(
        find.text('24 rows checked · 6 rows have extra copies'),
        findsOneWidget,
      );
      expect(find.text('Skipped until validation passes'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('View errors'), findsOneWidget);
      expect(find.text('Review students'), findsNothing);
      expect(find.textContaining('Duplicate of row'), findsNothing);
      await tap(tester, '18 duplicate rows found');
      expect(find.textContaining('Duplicate of row'), findsNWidgets(18));
      expect(find.textContaining('A10  Duplicate of row 4.'), findsOneWidget);
      expect(find.textContaining('A27  Duplicate of row 9.'), findsOneWidget);
      expect(find.text('Upload corrected file'), findsOneWidget);
      expect(find.text('Continue to SMA check'), findsNothing);
      expect(find.text('Confirm import'), findsNothing);
      expect(reads, 1);
    },
  );

  testWidgets(
    'a reopened file with conflicting admission numbers is still blocked',
    (tester) async {
      await showPage(
        tester,
        (req) async => json(
          plan([
            for (int n = 4; n <= 5; n++)
              {
                ...row(
                  1,
                  issues: [
                    {
                      'category': 'DUPLICATE',
                      'column': 0,
                      'message': 'Same admission number as row ${9 - n}.',
                    },
                    if (n == 4)
                      {
                        'category': 'STUDENT',
                        'column': 4,
                        'message': 'Check age.',
                        'warning': true,
                      },
                  ],
                ),
                'row': n,
              },
          ]),
        ),
      );
      expect(find.text('2 errors found'), findsOneWidget);
      expect(find.text('1 warning found'), findsOneWidget);
      expect(find.text('Skipped until validation passes'), findsOneWidget);
      await tap(tester, 'View errors');
      expect(find.textContaining('Same admission number'), findsNWidgets(2));
      expect(find.textContaining('Warning · Check age.'), findsOneWidget);
      expect(find.text('Continue to SMA check'), findsNothing);
      expect(find.text('Replace existing'), findsNothing);
    },
  );

  testWidgets(
    'warnings need explicit review before matching and never approve an import',
    (tester) async {
      var calls = 0;
      await showPage(tester, (req) async {
        if (req.method == 'GET') return json(initial);
        if (++calls == 1) {
          return json(
            plan([
              {
                ...row(
                  1,
                  issues: [
                    {
                      'category': 'BALANCE',
                      'column': 14,
                      'message': 'Verify amount.',
                      'warning': true,
                    },
                  ],
                ),
                'status': 'WARNING',
              },
            ]),
          );
        }
        expect(req.url.path, endsWith('/batches/f/review-warnings'));
        expect(jsonDecode(req.body), {'version': 'v1'});
        return json(plan([row(1, changed: true)], revision: 2));
      });
      await tap(tester, 'Choose file');
      expect(
        find.text('Waiting for you to review the warnings'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      await tap(tester, 'View warnings');
      expect(find.textContaining('Verify amount.'), findsOneWidget);
      expect(find.text('Confirm import'), findsNothing);
      expect(calls, 1);
      await tap(tester, 'Continue to SMA check');
      expect(calls, 2);
      expect(find.text('Replace existing'), findsOneWidget);
    },
  );

  testWidgets(
    'SMA conflicts after validation are separate from spreadsheet errors',
    (tester) async {
      var reads = 0;
      await showPage(tester, (req) async {
        if (req.method == 'POST') return json(checkpoint);
        return ++reads == 1
            ? json(initial)
            : json(
                plan([
                  row(
                    1,
                    issues: [
                      {
                        'column': 0,
                        'category': 'SMA',
                        'message': 'Student is inactive.',
                      },
                    ],
                  ),
                ]),
              );
      });
      await tap(tester, 'Choose file');
      expect(find.text('Validation passed'), findsOneWidget);
      expect(find.text('Conflicts with SMA records'), findsOneWidget);
      await tap(tester, 'View errors');
      expect(find.text('Resolve conflicts with SMA'), findsOneWidget);
      expect(find.textContaining('Student is inactive.'), findsOneWidget);
      expect(find.text('Confirm import'), findsNothing);
    },
  );

  testWidgets('a different draft revision between steps cannot be imported', (
    tester,
  ) async {
    var reads = 0;
    await showPage(tester, (req) async {
      if (req.method == 'POST') return json(checkpoint);
      return json(++reads == 2 ? plan([row(1)], revision: 2) : initial);
    });
    await tap(tester, 'Choose file');
    expect(find.text('Check interrupted'), findsOneWidget);
    expect(find.text('Review students'), findsNothing);
    await tap(tester, 'Refresh status');
    expect(find.text('Choose file'), findsOneWidget);
  });

  testWidgets(
    'a concurrent submission blocks imports until all decisions are recorded',
    (tester) async {
      var pending = 0;
      await showPage(tester, (req) async {
        if (req.method == 'POST') {
          pending = 2;
          return json({
            'message': 'A student import is awaiting approval.',
          }, 409);
        }
        return json({...initial, 'pendingApprovals': pending});
      });
      await tap(tester, 'Choose file');
      await tap(tester, 'Refresh status');
      expect(find.text('Student import awaiting approval'), findsOneWidget);
      expect(find.textContaining('2 changes need'), findsOneWidget);
      expect(find.text('Choose file'), findsNothing);
      pending = 1;
      await tap(tester, 'Refresh status');
      expect(find.textContaining('1 change needs'), findsOneWidget);
      expect(find.text('Choose file'), findsNothing);
      pending = 0;
      await tap(tester, 'Refresh status');
      expect(find.text('Choose file'), findsOneWidget);
    },
  );

  testWidgets(
    'an unreadable file displays its explanation and allows a new attempt',
    (tester) async {
      await showPage(
        tester,
        (req) async => req.method == 'POST'
            ? json({'message': 'Use the original column headings.'}, 400)
            : json(initial),
      );
      await tap(tester, 'Choose file');
      expect(find.text('Use the original column headings.'), findsOneWidget);
      expect(find.text('Errors detected'), findsOneWidget);
      await tap(tester, 'Close');
      expect(find.text('Choose file'), findsOneWidget);
    },
  );

  test('mapped columns beyond Z show correct spreadsheet references', () {
    expect(spreadsheetCell(0, 4), 'A4');
    expect(spreadsheetCell(26, 8), 'AA8');
    expect(spreadsheetCell(99, 14), 'CV14');
  });

  testWidgets(
    'only the chosen guardian profile can send the invitation, and only after confirmation',
    (tester) async {
      setupScreen(tester);
      var sent = 0;
      final family = {
        'id': 'G1',
        'name': 'Aba Addo',
        'reference': 'F-1',
        'phone': '233200000001',
        'confirmed': false,
        'linked': false,
        'invitation': 'PENDING',
        'children': 1,
        'disputes': 0,
        'corrections': 0,
      };
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((req) async {
          if (req.url.path.endsWith('/households')) return json([family]);
          if (req.method == 'POST') {
            expect(req.url.path, endsWith('/families/G1/invite'));
            sent++;
            return json({
              'guardian': 'Aba Addo',
              'deliveryStatus': 'SENT',
              'destination': '•••01',
              'paperCode': '01234567',
            });
          }
          expect(req.url.path, endsWith('/guardians/G1'));
          return json({
            'customGuardianId': 'G1',
            'firstName': 'Aba',
            'lastName': 'Addo',
            'status': 'APPROVED',
            'importedGuardian': true,
            'importedFamily': {
              ...family,
              if (sent > 0) 'invitation': 'CODE_SENT',
            },
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ImportedFamilies(
            api: api,
            school: 'S1',
            onOpenHousehold: (context, row) => openGuardianProfile(
              context: context,
              api: api,
              school: 'S1',
              guardianId: row['id'] as String,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Invite parent'), findsNothing);
      expect(find.text('Send invitation'), findsNothing);
      await tap(tester, 'Aba Addo');
      expect(find.text('Enable login'), findsNothing);
      await tap(tester, 'Invite parent');
      expect(
        find.textContaining('SMS to +233200000001 for Aba Addo'),
        findsOneWidget,
      );
      await tap(tester, 'Cancel');
      expect(sent, 0);
      await tap(tester, 'Invite parent');
      await tap(tester, 'Send invitation');
      expect(sent, 1);
      expect(find.text('Print letter'), findsOneWidget);
      await tap(tester, 'Close');
      expect(find.text('Send new invitation'), findsOneWidget);
      expect(find.text('Cancel invitation'), findsOneWidget);
    },
  );
}
