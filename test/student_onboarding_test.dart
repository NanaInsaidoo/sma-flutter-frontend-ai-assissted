import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/account_access/data/account_access_api_client.dart';
import 'package:school_management_app/src/account_access/presentation/account_activation_screen.dart';
import 'package:school_management_app/src/admissions/data/admissions_api_client.dart';
import 'package:school_management_app/src/admissions/presentation/student_onboarding.dart';
import 'package:school_management_app/src/guardian/data/guardian_portal_api_client.dart';
import 'package:school_management_app/src/guardian/presentation/guardian_portal_screen.dart';

http.Response response(Object data) => http.Response(
  jsonEncode(data),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  test(
    'register dates accept the date arrays returned by the server',
    () async {
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient(
          (r) async => response({
            'start': [2027, 1, 1],
            'balanceDate': [2026, 12, 31],
            'expiresAt': [2027, 1, 2, 7, 5],
          }),
        ),
      );
      final record = await api.registerRequest('SCH-1', 'setup');
      expect(record['start'], '2027-01-01');
      expect(record['balanceDate'], '2026-12-31');
      expect(record['expiresAt'], '2027-01-02T07:05:00.000');
    },
  );

  testWidgets('finish one file and return to a fresh upload', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    bool imported = false;
    Map<String, dynamic> file(String id, String name, String status) => {
      'id': id,
      'fileName': '$id.xlsx',
      'balanceDate': [2027, 1, 1],
      'imported': status == 'IMPORTED' ? 1 : 0,
      'balance': 100,
      'households': 1,
      'placements': {'KG2 - Section 2': 1},
      'rows': [
        {
          'row': 4,
          'values': [
            id,
            name,
            '',
            'Addo',
            '2020-05-15',
            'Female',
            'KG2',
            'Section 2',
            'G-1',
            'Kwaku',
            'Addo',
            'Father',
            '0201300049',
            '',
            '100',
          ],
          'status': status,
          'issues': [],
        },
      ],
    };
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((r) async {
        final path = r.url.path;
        if (path.endsWith('/setup')) {
          return response({
            'school': 'Maple Academy',
            'year': '2026-2027',
            'term': 'Third Term',
          });
        }
        if (path.endsWith('/batches')) {
          return response([
            {
              'id': 'earlier',
              'fileName': 'Earlier.xlsx',
              'balanceDate': '2027-01-01',
              'imported': 1,
              'total': 1,
            },
          ]);
        }
        if (path.endsWith('/batches/earlier')) {
          return response(file('earlier', 'Esi', 'IMPORTED'));
        }
        if (path.endsWith('/households')) return response([]);
        if (path.endsWith('/batches/KG/import')) {
          expect(jsonDecode(r.body), {
            'ready': 1,
            'total': 100,
            'version': '1',
            'confirmed': true,
          });
          imported = true;
          return response({
            'version': '1',
            'batches': [file('KG', 'Ama', 'IMPORTED')],
          });
        }
        expect(path, endsWith('/plan'));
        return response({
          'version': imported ? '' : '1',
          'batches': [if (!imported) file('KG', 'Ama', 'READY')],
        });
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StudentOnboarding(api: api, school: 'SCH-1'),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    expect(find.text('Choose file'), findsNothing);
    expect(find.textContaining('Ama Addo'), findsOneWidget);
    expect(find.text('View summary'), findsNothing);
    expect(
      find.textContaining(RegExp('batch', caseSensitive: false)),
      findsNothing,
    );
    await tap('Confirm import');
    expect(find.text('1 student will be imported.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining(RegExp('GH₵|household|Grade / section')),
      ),
      findsNothing,
    );
    expect(find.textContaining('to send for approval'), findsNothing);
    expect(find.textContaining('unchanged'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.textContaining('bursar'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Import'))
          .onPressed,
      isNotNull,
    );
    await tap('Back');
    expect(imported, isFalse);
    await tap('Confirm import');
    await tap('Import');
    expect(imported, isTrue);
    expect(find.text('Import finished'), findsOneWidget);
    expect(find.text('Students added'), findsOneWidget);
    expect(find.text('Replacements sent for approval'), findsOneWidget);
    expect(find.text('Unchanged'), findsOneWidget);
    await tap('Import history');
    await tap('Earlier.xlsx');
    expect(find.textContaining('Esi Addo'), findsOneWidget);
    expect(find.text('Cancel import'), findsNothing);
    await tap('Back');
    expect(find.text('Import finished'), findsOneWidget);
    await tap('Import another file');
    expect(find.text('Choose file'), findsOneWidget);
    expect(find.textContaining('Ama Addo'), findsNothing);
    const followUp = 'Family onboarding';
    await tap(followUp);
    expect(find.widgetWithText(AppBar, followUp), findsOneWidget);
    expect(find.text('Awaiting confirmation (0)'), findsOneWidget);
  });

  testWidgets('sort and filter the file before paging', (tester) async {
    tester.view.physicalSize = const Size(1150, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final rows = [
      for (int i = 1; i <= 30; i++)
        {
          'row': i + 3,
          'values': [
            'MAP-$i',
            'Pupil',
            '',
            'Asare',
            '2018-01-01',
            'Male',
            'Basic 1',
            i <= 25 ? 'Section 1' : 'Section 2',
            'G-$i',
            'Ama',
            'Asare',
            'Mother',
            '0200000000',
            '',
            '$i',
          ],
          'status': 'READY',
          'issues': [],
        },
    ];
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/setup')) {
          return response({
            'school': 'Maple',
            'year': '2026-2027',
            'term': 'Third Term',
          });
        }
        if (request.url.path.endsWith('/batches')) return response([]);
        return response({
          'version': '1',
          'ready': 30,
          'households': 30,
          'balance': 465,
          'batches': [
            {
              'id': '1',
              'balanceDate': '2027-01-01',
              'fileName': 'Test.xlsx',
              'imported': 0,
              'balance': 465,
              'households': 30,
              'rows': rows,
            },
          ],
        });
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StudentOnboarding(api: api, school: 'SCH-1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1–25 of 30'), findsOneWidget);
    await tester.tap(find.text('Amount owed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Amount owed'));
    await tester.pumpAndSettle();
    expect(find.text('GH₵30.00'), findsOneWidget);
    expect(find.text('GH₵1.00'), findsNothing);
    await tester.ensureVisible(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('26–30 of 30'), findsOneWidget);
    expect(find.text('GH₵1.00'), findsOneWidget);
    await tester.tap(find.text('All sections'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Basic 1 · Section 2').last);
    await tester.pumpAndSettle();
    expect(find.text('GH₵30.00'), findsOneWidget);
    expect(find.text('GH₵1.00'), findsNothing);
    expect(find.text('Confirm import'), findsOneWidget);
    expect(find.text('Cancel import'), findsOneWidget);
    expect(find.text('Replace file'), findsNothing);
    expect(find.text('Upload corrected file'), findsNothing);
    await tester.ensureVisible(find.text('Confirm import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm import'));
    await tester.pumpAndSettle();
    expect(find.text('30 students will be imported.'), findsOneWidget);
  });

  testWidgets('confirm changes and new students in a single import', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final rows = [
      for (int i = 4; i <= 9; i++)
        {
          'row': i,
          'values': [
            'MAP-$i',
            'Pupil $i',
            'Ama',
            'Asare',
            '2018-01-01',
            'Female',
            'Basic 1',
            'Section 1',
            'G-$i',
            'Ama',
            'Asare',
            'Mother',
            '0200000000',
            '',
            '0',
          ],
          'status': i == 9 ? 'READY' : 'EXISTING',
          'issues': [],
          'changes': [
            if (i < 6)
              {'field': 'Middle name', 'current': 'Akua', 'proposed': 'Ama'},
            if (i == 4)
              {'field': 'Gender', 'current': 'Other', 'proposed': 'Female'},
          ],
        },
    ];
    Map<String, dynamic>? submitted;
    String? reviewedPath;
    final file = {
      'id': '1',
      'balanceDate': '2027-01-01',
      'fileName': 'Test.xlsx',
      'imported': 0,
      'placements': {'Basic 1 - Section 1': 1},
      'balance': 0,
      'households': 1,
      'rows': rows,
    };
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/setup')) {
          return response({
            'school': 'Maple',
            'year': '2026-2027',
            'term': 'Third Term',
          });
        }
        if (request.url.path.endsWith('/batches')) return response([]);
        if (request.url.path.endsWith('/replacements')) {
          expect(request.method, 'GET');
          reviewedPath = request.url.path;
          return response({
            'version': '1',
            'students': rows.take(2).toList(),
            'approvers': [
              {'id': 4, 'name': 'Kwame Mensah'},
            ],
          });
        }
        if (request.url.path.endsWith('/batches/1/import')) {
          submitted = jsonDecode(request.body) as Map<String, dynamic>;
          return response({
            'pendingApprovals': 2,
            'version': '1',
            'ready': 1,
            'balance': 0,
            'households': 1,
            'batches': [
              {...file, 'imported': 1},
            ],
          });
        }
        return response({
          'version': '1',
          'ready': 1,
          'balance': 0,
          'households': 2,
          'placements': {'Basic 1 - Section 1': 2},
          'batches': [file],
        });
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StudentOnboarding(api: api, school: 'SCH-1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.text('5 students are already in SMA.'), findsOneWidget);
    expect(find.text('Already exists (changes detected)'), findsNWidgets(2));
    expect(find.text('Already exists (exact match)'), findsNWidgets(3));
    await tester.ensureVisible(find.text('Replace existing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace existing'));
    await tester.pumpAndSettle();
    expect(reviewedPath, endsWith('/batches/1/replacements'));
    expect(find.textContaining('2 records will be replaced'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(submitted, isNull);
    await tester.tap(find.text('Replace existing'));
    await tester.pumpAndSettle();
    expect(find.text('1 student will be imported.'), findsOneWidget);
    expect(find.textContaining('remain unchanged'), findsNothing);
    expect(find.textContaining('2 records will be replaced'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Import and send for approval'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Verified register',
    );
    await tester.pumpAndSettle();
    expect(submitted, isNull);
    await tester.tap(find.text('Import and send for approval'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('2 replacements sent for approval'),
      findsOneWidget,
    );
    expect(find.text('Import another file'), findsNothing);
    expect(find.text('Changes sent for approval'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Student import awaiting approval'), findsOneWidget);
    expect(find.text('Import another file'), findsNothing);
    expect(submitted, {
      'version': '1',
      'ready': 1,
      'total': 0,
      'confirmed': true,
      'replacements': {
        '1': [4, 5],
      },
      'approverId': 4,
      'reason': 'Verified register',
    });
  });

  testWidgets('exact matches can be inspected or cancelled without importing', (
    tester,
  ) async {
    bool deleted = false;
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((r) async {
        if (r.url.path.endsWith('/setup')) {
          return response({
            'school': 'Maple Academy',
            'year': '2026-2027',
            'term': 'Third Term',
          });
        }
        if (r.url.path.endsWith('/batches')) return response([]);
        expect(r.url.path, isNot(contains('/replacements')));
        expect(r.method, isNot('POST'));
        if (r.method == 'DELETE') {
          expect(r.url.path, endsWith('/batches/1'));
          expect(jsonDecode(r.body), {'version': '1'});
          deleted = true;
          return response({'version': '', 'ready': 0, 'batches': []});
        }
        return response({
          'version': '1',
          'ready': 0,
          'batches': [
            {
              'id': '1',
              'fileName': 'Maple.xlsx',
              'balanceDate': '2027-01-01',
              'imported': 0,
              'rows': [
                for (var n = 1; n <= 6; n++)
                  {
                    'row': n + 3,
                    'values': [
                      '$n',
                      'Pupil $n',
                      '',
                      'Asare',
                      '2018-01-02',
                      'Male',
                      'Basic 1',
                      'Section 1',
                      'G-2',
                      'Kojo',
                      'Asare',
                      'Father',
                      '0200000012',
                      '',
                      '50',
                    ],
                    'status': 'EXISTING',
                    'issues': [],
                  },
              ],
            },
          ],
        });
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StudentOnboarding(api: api, school: 'SCH-1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('All 6 students already exist'), findsOneWidget);
    expect(find.text('1, 2, 3 +3 more'), findsOneWidget);
    expect(find.textContaining('matches SMA exactly'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Cancel import'), findsOneWidget);
    await tester.tap(find.text('View matches'));
    await tester.pumpAndSettle();
    expect(deleted, isFalse);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.text('Already exists (exact match)'), findsNWidgets(6));
    expect(find.text('Cancel import'), findsOneWidget);
    expect(find.text('All 6 students are already in SMA.'), findsOneWidget);
    expect(find.textContaining('All records match exactly.'), findsOneWidget);
    expect(find.text('Replace existing'), findsNothing);
    expect(find.text('Confirm import'), findsNothing);
    await tester.ensureVisible(find.text('Cancel import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(deleted, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        home: StudentOnboarding(api: api, school: 'SCH-1'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel import'));
    await tester.pumpAndSettle();
    expect(deleted, isTrue);
    expect(find.text('Choose file'), findsOneWidget);
  });

  testWidgets(
    'show the spreadsheet cells and replace the file instead of editing rows',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((r) async {
          if (r.url.path.endsWith('/setup')) {
            return response({
              'school': 'Maple Academy',
              'year': '2026-2027',
              'term': 'Third Term',
            });
          }
          if (r.url.path.endsWith('/batches')) return response([]);
          return response({
            'version': '1',
            'ready': 0,
            'batches': [
              {
                'id': '1',
                'fileName': 'KG.xlsx',
                'balanceDate': '2027-01-01',
                'imported': 0,
                'rows': [
                  {
                    'row': 37,
                    'values': [
                      '1',
                      'Ama',
                      '',
                      'Addo',
                      '2020-05-15',
                      'Female',
                      'KG2',
                      '',
                      'G1',
                      'Kwaku',
                      'Addo',
                      'Father',
                      '0200000001',
                      '',
                      '0',
                    ],
                    'status': 'ERROR',
                    'issues': [
                      {'column': 7, 'message': 'Enter section.'},
                    ],
                  },
                  {
                    'row': 38,
                    'values': [
                      '2',
                      'Kofi',
                      '',
                      'Badu',
                      '2020-05-15',
                      'Male',
                      'KG2',
                      'Section 1',
                      'G2',
                      'Ama',
                      'Badu',
                      'Mother',
                      '0200000002',
                      '',
                      '0',
                    ],
                    'status': 'UNCHECKED',
                    'issues': [],
                  },
                ],
              },
            ],
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: StudentOnboarding(api: api, school: 'SCH-1'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Confirm import'), findsNothing);
      expect(find.text('Fix spreadsheet errors'), findsOneWidget);
      expect(find.textContaining('H37'), findsOneWidget);
      expect(find.textContaining('Kofi Badu'), findsNothing);
      expect(find.textContaining('Already exists'), findsNothing);
      expect(find.text('Replace existing'), findsNothing);
      expect(find.text('Upload corrected file'), findsOneWidget);
      expect(find.text('Cancel import'), findsOneWidget);
      expect(find.text('Replace file'), findsNothing);
      expect(find.text('Fix row'), findsNothing);
      expect(find.text('Approve batch'), findsNothing);
    },
  );

  testWidgets('imported guardian uses SMS, paper code and a child birth date', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1050, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = AccountAccessApiClient(
      client: MockClient((r) async {
        if (r.method == 'GET') {
          return response({
            'registerActivation': true,
            'schoolName': 'Cedar Academy',
            'deliveryChannel': 'SMS',
            'maskedDestination': '***0049',
            'accountType': 'GUARDIAN',
            'status': 'CODE_SENT',
          });
        }
        expect(
          jsonDecode(r.body),
          containsPair('childDateOfBirth', '2020-05-15'),
        );
        expect(jsonDecode(r.body), containsPair('paperCode', '00432109'));
        expect(jsonDecode(r.body), containsPair('code', '123456'));
        return response({
          'activationSession': 'test',
          'accountType': 'GUARDIAN',
          'schoolName': 'Cedar Academy',
        });
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AccountActivationScreen(
          token: 'invite',
          api: api,
          onGoToLogin: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('First name'), findsNothing);
    await tester.enterText(find.byType(TextFormField).at(0), '123456');
    await tester.enterText(find.byType(TextFormField).at(1), '00432109');
    await tester.enterText(find.byType(TextFormField).at(2), '2020-05-15');
    await tester.tap(find.text('Verify invitation'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your account access'), findsOneWidget);
  });

  testWidgets('parent confirms every child before accessing the dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var confirmed = false;
    final api = GuardianPortalApiClient(
      accessToken: 'test',
      client: MockClient((r) async {
        if (r.url.path.endsWith('/me')) {
          return response({
            'schoolName': 'Cedar Academy',
            'pendingFamilyConfirmations': confirmed ? [] : ['G-1'],
          });
        }
        if (r.url.path.endsWith('/confirmation')) {
          if (r.method == 'PUT') {
            final payload = jsonDecode(r.body) as Map;
            expect(payload['children'].single['reviewed'], true);
            expect(payload['confirmed'], true);
            expect(payload['reason'], 'PARENT_REQUEST');
            expect(payload['baseVersion'], 'family-v1');
            confirmed = true;
          }
          return response({
            'id': 'G-1',
            'name': 'Kwaku Addo',
            'phone': '233201300049',
            'confirmed': confirmed,
            'guardianDob': '1980-03-20',
            'baseVersion': 'family-v1',
            'address': 'Accra',
            'revision': 0,
            'children': [
              {
                'id': 'STU-1',
                'name': 'Ama Addo',
                'placement': 'KG2 - Section 1',
                'dateOfBirth': '2020-05-15',
                'relationship': 'Father',
                'balance': 400,
                'balanceDate': '2026-12-31',
              },
            ],
          });
        }
        return response([]);
      }),
    )..schoolId = 'SCH-1';
    await tester.pumpWidget(
      MaterialApp(
        home: GuardianPortalScreen(api: api, onLogout: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Confirm your family details'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('family-edit-reason')), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextField, 'Residential address'),
      'New address',
    );
    await tester.pumpAndSettle();
    final reason = find.byKey(const Key('family-edit-reason'));
    await tester.ensureVisible(reason);
    await tester.pumpAndSettle();
    await tester.tap(reason);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parent request').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Confirm family details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm family details'));
    await tester.pumpAndSettle();
    expect(confirmed, isTrue);
    expect(find.text('Confirm your family details'), findsNothing);
  });
}
