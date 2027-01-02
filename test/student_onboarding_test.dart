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

  testWidgets(
    'resume a register, fix its section and approve only the reviewed rows',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final values = [
        '0001',
        'Ama',
        '',
        'Addo',
        '2020-05-15',
        'Female',
        'KG2',
        '',
        'G-1',
        'Kwaku',
        'Addo',
        'Father',
        '0201300049',
        '',
        '400',
      ];
      var revision = 0;
      bool approved = false;
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((r) async {
          if (r.url.path.endsWith('/setup')) {
            return response({
              'school': 'Cedar Academy',
              'year': '2026-2027',
              'term': 'Third Term',
              'columns': List.generate(
                15,
                (n) => n == 7 ? 'Section' : 'Column $n',
              ),
              'classes': {
                'KG2': ['Section 1', 'Section 2'],
              },
              'genders': ['Male', 'Female'],
              'relationships': ['Father'],
            });
          }
          if (r.url.path.endsWith('/batches')) {
            return response([
              {
                'fileName': 'Cedar.xlsx',
                'total': 1,
                'imported': 0,
                'balanceDate': '2026-12-31',
                'id': 'test',
              },
            ]);
          }
          if (r.method == 'PUT') {
            final payload = jsonDecode(r.body) as Map;
            expect(payload['revision'], 0);
            expect(payload['values'][7], 'Section 2');
            values[7] = 'Section 2';
            revision++;
          }
          if (r.url.path.endsWith('/approve')) {
            expect(jsonDecode(r.body), {
              'revision': 1,
              'readyRows': [37],
              'total': 400,
              'confirmed': true,
            });
            approved = true;
            revision++;
          }
          return response({
            'id': 'test',
            'fileName': 'Cedar.xlsx',
            'balanceDate': '2026-12-31',
            'revision': revision,
            'rows': [
              {
                'row': 37,
                'values': values,
                'status': approved
                    ? 'IMPORTED'
                    : revision == 0
                    ? 'ERROR'
                    : 'READY',
                'issues': revision == 0
                    ? [
                        {'column': 7, 'message': 'Enter section.'},
                      ]
                    : [],
              },
            ],
            'imported': approved ? 1 : 0,
            'balance': 400,
            'households': 1,
            'placements': {'KG2 - Section 2': 1},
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

      await tap('Cedar.xlsx');
      expect(find.textContaining('H37'), findsOneWidget);
      await tap('Fix row');
      await tap('Section');
      await tap('Section 2');
      await tap('Save correction');
      await tap('Review import (1)');
      expect(find.text('1 student · 1 household'), findsOneWidget);
      expect(find.text('KG2 - Section 2'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Approve 1 student'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tap('Approve 1 student');
      expect(approved, isTrue);
      expect(find.text('Imported (1)'), findsOneWidget);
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
