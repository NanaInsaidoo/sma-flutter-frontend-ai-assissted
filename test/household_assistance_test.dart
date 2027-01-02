import 'dart:async';
import 'dart:convert';
import 'package:school_management_app/src/common/impersonation_bar.dart';
import 'package:school_management_app/src/common/approver_picker.dart';
import 'package:school_management_app/src/guardian/data/guardian_portal_api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/admissions/data/admissions_api_client.dart';
import 'package:school_management_app/src/admissions/presentation/admissions_screen.dart';
import 'package:school_management_app/src/admissions/presentation/imported_families.dart';
import 'package:school_management_app/src/admissions/presentation/household_assistance.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

http.Response json(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class HouseholdMock {
  int loads = 0;
  bool confirmed = false;
  bool imported = true;
  bool rejectConfirmation = false;
  bool hasDispute = false;
  final endings = <Map<String, dynamic>>[];
  bool importedOnly = false;
  bool moved = false;
  final guardian = {
    'customGuardianId': 'G1',
    'householdId': 164,
    'firstName': 'Akosua',
    'lastName': 'Sarpong',
    'status': 'APPROVED',
    'isPrimary': true,
    'occupation': ['Nurse'],
    'householdName': 'Sarpong Household',
    'householdPublicId': 'HHD1234567890',
    'contactInfo': {
      'personalPhoneNumber': ['0244000000'],
      'phoneNetworks': ['MTN'],
    },
  };
  final saves = <String, Map<String, dynamic>>{};
  final members = [
    {'id': 'G1', 'student': false, 'complete': false},
    {'id': 'S1', 'student': true, 'complete': false},
    {'id': 'S2', 'student': true, 'complete': false},
  ];
  final students = [
    for (final i in [1, 2])
      {
        'customStudentId': 'S$i',
        'status': 'ACTIVE',
        'householdId': 164,
        'firstName': i == 1 ? 'Abena' : 'Kwesi',
        'lastName': 'Sarpong',
        'sectionName': 'Section $i',
        'gradeName': i == 1 ? 'KG2' : 'Basic 3',
      },
  ];
  Map<String, Object> get family => {
    'householdId': 164,
    'householdName': 'Sarpong Household',
    'publicId': 'HHD1234567890',
    'id': 'G1',
    'name': 'Akosua Sarpong',
    'children': 2,
    if (imported) 'reference': 'MAP-G01',
    'portalStatus': 'INVITATION_NEEDED',
    'confirmed': confirmed,
    'disputes': hasDispute ? 1 : 0,
    'corrections': 0,
    'guardianComplete': members.first['complete']!,
    'childrenComplete': members.skip(1).every((m) => m['complete'] == true),
  };
  final sessionRequests = <String>[];
  int remainingSeconds = 1800;

  Future<http.Response> send(http.Request req) async {
    var path = req.url.path;
    if (path.contains('/parent-sessions')) {
      expect(req.headers['Authorization'], 'Bearer test');
      sessionRequests.add('${req.method} $path');
      final suffix = path.split('/parent-sessions').last;
      if (suffix == '') {
        expect(req.method, 'POST');
        expect(jsonDecode(req.body), {'guardianId': 'G1', 'householdId': 164});
      }
      if (suffix == '' || suffix == '/session1') {
        return json({
          'id': 'session1',
          'staffName': 'Ama Mensah',
          'actions': 3,
          'remainingSeconds': remainingSeconds,
          'household': {'summary': family, 'members': members},
        });
      }
      if (suffix.startsWith('/session1/views/')) {
        expect(req.method, 'POST');
        return http.Response('', 204);
      }
      if (suffix == '/session1/me') {
        return json({
          'guardianName': 'Akosua Sarpong',
          'schoolName': 'Maple Academy',
          'customGuardianId': 'G1',
          'termName': 'Third Term',
          'academicYear': '2026-2027',
          'children': [
            for (final student in students)
              {
                ...student,
                'studentName': "${student['firstName']} Sarpong",
                'gradeLevel': student['gradeName'],
                'stream': student['sectionName'],
              },
          ],
        });
      }
      if (suffix == '/session1/profile') return json(guardian);
      if (suffix == '/session1/household/guardians') return json([]);
      if (suffix == '/session1/end') {
        path = '/register/households/164/end-assistance';
      }
      if (suffix.contains('/guardian-form')) {
        path = suffix.replaceFirst('/guardian-form', '/guardians/G1');
      }
      if (suffix.endsWith('/academics')) return json({});
      if (suffix.endsWith('/reports') || suffix.endsWith('/attendance')) {
        return json([]);
      }
    }
    if (path.endsWith('/directory')) {
      return json({
        'guardians': [guardian],
        'studentCounts': {'164': 2},
      });
    }
    if (path.endsWith('/register/households')) {
      importedOnly = req.url.queryParameters['importedOnly'] == 'true';
      loads++;
      return json([family]);
    }
    if (path.endsWith('/register/households/164/end-assistance') &&
        req.method == 'POST') {
      final request = jsonDecode(req.body) as Map<String, dynamic>;
      endings.add(request);
      if (request['confirm'] == true) {
        if (rejectConfirmation) {
          return json({'message': 'The family has a saved draft.'}, 409);
        }
        confirmed = true;
      }
      return http.Response('', 204);
    }
    if (path.endsWith('/families/G1/resolve') && req.method == 'POST') {
      saves['resolution'] = jsonDecode(req.body) as Map<String, dynamic>;
      hasDispute = false;
      return json({'children': []});
    }
    if (path.endsWith('/families/G1') && req.method == 'GET') {
      return json({
        ...family,
        'phone': '233200000001',
        'children': [
          for (final student in students)
            {
              'id': student['customStudentId'],
              'name': student['firstName'],
              if (hasDispute && student['customStudentId'] == 'S1')
                'dispute': 'Please check my payment',
              'balanceDate': '2027-01-01',
              'balance': 0,
            },
        ],
      });
    }
    if (path.endsWith('/students/filter')) return json(students);
    if (req.method == 'GET' && path.endsWith('/guardians/G1')) {
      return json(guardian);
    }
    if (req.method == 'PUT' && path.endsWith('/guardians/G1/contact-info')) {
      saves['G1'] = jsonDecode(req.body) as Map<String, dynamic>;
      members.first['complete'] = true;
      return json(guardian);
    }
    if (req.method == 'PUT' && path.endsWith('/guardians/G1/occupation')) {
      saves['occupation'] = jsonDecode(req.body) as Map<String, dynamic>;
      return json(guardian);
    }
    if (path.endsWith('/record-changes/context')) {
      final id = req.url.pathSegments.reversed.elementAt(2);
      return json({
        'baseVersion': 'v1',
        'student': {
          ...students.firstWhere((s) => s['customStudentId'] == id),
          if (moved) 'householdId': 165,
          'dateOfBirth': '2019-02-01',
          'gender': {'id': 1, 'name': 'Female'},
          'religion': {'religionId': '2', 'religionName': 'None'},
          'languageSpoken': ['Twi'],
        },
        'approvers': [
          {'id': 2, 'name': 'Admin Two'},
        ],
      });
    }
    if (req.method == 'POST' &&
        path.endsWith('/students/S1/record-changes/preview')) {
      return json({'requiresApproval': true, 'detailSections': []});
    }
    if (req.method == 'POST' && path.endsWith('/students/S1/record-changes')) {
      saves['S1'] = jsonDecode(req.body) as Map<String, dynamic>;
      return json({'status': 'PENDING_APPROVAL'});
    }
    if (req.method == 'GET' && path.contains('/students/S')) {
      return json(
        students.firstWhere(
          (s) => s['customStudentId'] == req.url.pathSegments.last,
        ),
      );
    }
    if (path.endsWith('/current-term/MAPLE')) {
      return json({
        'id': 3,
        'startDate': '2026-12-31',
        'endDate': '2027-01-16',
      });
    }
    if (path.endsWith('/admissions/school/MAPLE')) return json([]);
    if (req.method == 'GET' &&
        path.endsWith('/register/households/164/profiles')) {
      return json({'summary': family, 'members': members});
    }
    if (path.endsWith('/genders')) {
      return json([
        {'id': 1, 'name': 'Female'},
      ]);
    }
    if (path.endsWith('/occupations')) {
      return json([
        {'id': 1, 'name': 'Nurse'},
        {'id': 2, 'name': 'Farmer'},
      ]);
    }
    if (path.endsWith('/religions')) {
      return json([
        {'id': 2, 'name': 'None'},
      ]);
    }
    if (path.endsWith('/languages')) {
      return json([
        {'id': 3, 'name': 'Twi'},
      ]);
    }
    if (path.contains('/lookup/') ||
        path.endsWith('/grade-levels/school/MAPLE')) {
      return json([]);
    }
    fail('Unexpected request ${req.method} $path');
  }
}

Future<void> start(
  WidgetTester tester,
  HouseholdMock school, {
  double width = 1600,
  bool viaAdmissions = false,
  bool canImport = true,
}) async {
  tester.view.physicalSize = Size(width, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = AdmissionsApiClient(
    accessToken: 'test',
    client: MockClient(school.send),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: viaAdmissions ? AppTheme.light : null,
      home: viaAdmissions
          ? Scaffold(
              body: AdmissionsScreen(
                api: api,
                customSchoolId: 'MAPLE',
                canImport: canImport,
              ),
            )
          : ImportedFamilies(
              api: api,
              school: 'MAPLE',
              importedOnly: false,
              onOpenHousehold: (context, family, assist) =>
                  openProfileHousehold(context, api, 'MAPLE', family, assist),
            ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);

Finder action(String id, String label) => find.descendant(
  of: find.byKey(ValueKey('assist-$id')),
  matching: find.text(label),
);

final endButton = find.widgetWithText(FilledButton, 'End session');
final verification = find.text(
  'I verified the guardian’s identity and reviewed the family details with them.',
);

Future<void> leaveUnchecked(WidgetTester tester) async {
  await tap(tester, find.text('End session'));
  expect(find.text('End assistance session?'), findsOneWidget);
  await tap(tester, endButton);
}

void main() {
  testWidgets(
    'Parent dashboard times out even before the server sends headers',
    (tester) async {
      final pending = Completer<http.Response>();
      final staff = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((_) => pending.future),
      );
      final portal = staff.parentEditor('MAPLE', 'session1').parentView(() {});
      final result = expectLater(
        portal.dashboard(),
        throwsA(isA<GuardianPortalException>()),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 21));
      await result;
      pending.complete(json({}));
      await tester.pump();
    },
  );

  test(
    'Portal access is read-only for parent-only actions during impersonation',
    () async {
      var calls = 0;
      final staff = AdmissionsApiClient(
        accessToken: 'staff',
        client: MockClient((req) async {
          calls++;
          return json({});
        }),
      );
      final portal = staff.parentEditor('MAPLE', 'session1').parentView(() {});
      final denied = throwsA(isA<GuardianPortalException>());
      await expectLater(
        portal.submitPayment(
          studentId: 'S1',
          amount: 1,
          paymentMethod: 'CASH',
          idempotencyKey: 'demo',
        ),
        denied,
      );
      await expectLater(portal.markFeeNotificationRead(1), denied);
      await expectLater(portal.blockGuardian('G2', 'testing'), denied);
      await expectLater(portal.restoreGuardian('G2'), denied);
      await expectLater(
        portal.confirmFamily('G1', {'confirmed': true}),
        denied,
      );
      await expectLater(
        portal.mergeGuardianAccounts(
          otherUsername: 'a',
          otherPassword: '',
          canonicalUsername: 'b',
          canonicalPassword: '',
        ),
        denied,
      );
      expect(calls, 0);
    },
  );

  testWidgets(
    'Parent portal access opens directly without an invitation and blocks nested sessions',
    (tester) async {
      final school = HouseholdMock();
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient(school.send),
      );
      final card = Builder(
        builder: (context) => ImportedGuardianAccess(
          api: api,
          school: 'MAPLE',
          family: {
            ...school.family,
            'invitation': 'PENDING',
            'phone': '233200000000',
          },
          onAssist: () =>
              openProfileHousehold(context, api, 'MAPLE', school.family, true),
          refresh: () {},
        ),
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: card)));
      expect(find.textContaining('Invitation needed'), findsOneWidget);
      expect(find.text('Invite parent'), findsOneWidget);
      await tap(tester, find.text('Impersonate parent'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Impersonating Akosua Sarpong'), findsOneWidget);
      await tap(tester, find.text('End session'));
      expect(find.text('Parent portal access'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(school.endings.single['confirm'], isFalse);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SchoolAdminImpersonationScope(child: card)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Impersonate parent'), findsNothing);
      expect(find.text('Invite parent'), findsNothing);
      expect(find.text('Correct phone'), findsNothing);
    },
  );

  testWidgets(
    'Impersonation opens an unactivated family, scopes edits and returns to staff',
    (tester) async {
      final school = HouseholdMock();
      await start(tester, school, viaAdmissions: true);
      await tap(tester, find.text('Family onboarding'));
      await tap(tester, find.text('Impersonate parent'));
      expect(find.text('Impersonating Akosua Sarpong'), findsOneWidget);
      expect(find.text('Initiated by Ama Mensah'), findsOneWidget);
      expect(find.text('Activity logged'), findsOneWidget);
      await tap(tester, find.byKey(const Key('guardian-nav-messages')));
      expect(
        school.sessionRequests.where(
          (url) => url.endsWith('/session1/views/messages'),
        ),
        hasLength(1),
      );
      await tap(tester, find.byKey(const Key('guardian-nav-home')));
      expect(find.text('Hello, Akosua'), findsOneWidget);
      expect(find.text('Kwesi Sarpong'), findsWidgets);
      expect(find.text('Pay school fees'), findsNothing);
      expect(find.text('Sign out'), findsNothing);
      await tap(tester, find.byKey(const Key('guardian-nav-account')));
      expect(find.text('Connect another guardian account'), findsNothing);
      for (final width in [1000.0, 1600.0]) {
        tester.view.physicalSize = Size(width, 1080);
        await tester.pumpAndSettle();
      }
      for (final path in ['/profile', '/household/guardians']) {
        expect(
          school.sessionRequests.where((url) => url.endsWith(path)),
          hasLength(1),
        );
      }
      await tap(tester, find.text('Edit details'));
      expect(find.text('Edit Guardian'), findsOneWidget);
      await tap(tester, find.byKey(const Key('admission-drawer-step-1')));
      expect(
        tester.widget<TextField>(field('Primary phone number')).readOnly,
        isTrue,
      );
      await tester.enterText(
        field('Primary email address'),
        'test@example.test',
      );
      await tap(tester, find.text('Save changes'));
      expect(school.saves['G1']?['email'], 'test@example.test');
      expect(
        school.sessionRequests.any(
          (path) => path.endsWith('/session1/guardian-form/contact-info'),
        ),
        isTrue,
      );
      await tap(tester, find.byKey(const Key('guardian-nav-home')));
      await tap(tester, find.text('Abena Sarpong').first);
      await tap(tester, find.text('Edit child profile'));
      expect(find.text('Edit Student'), findsOneWidget);
      expect(find.text('Abena'), findsOneWidget);
      expect(
        school.sessionRequests.any(
          (path) =>
              path.endsWith('/session1/students/S1/record-changes/context'),
        ),
        isTrue,
      );
      await tap(tester, find.byIcon(Icons.close_rounded).last);
      await tap(tester, find.text('End session'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        school.sessionRequests.where((path) => path.endsWith('/academics')),
        hasLength(1),
      );
      expect(school.endings.single['confirm'], isFalse);
      expect(find.text('Family onboarding'), findsOneWidget);
      expect(find.text('Impersonating Akosua Sarpong'), findsNothing);
      expect(school.loads, 2);
    },
  );

  testWidgets(
    'Household profiles opens the same portal and retains child approval controls',
    (tester) async {
      final school = HouseholdMock()..imported = false;
      await start(tester, school);
      await tap(tester, find.text('Impersonate parent'));
      await tap(tester, find.text('Abena Sarpong').first);
      await tap(tester, find.text('Edit child profile'));
      expect(find.text('Documents'), findsNothing);
      await tester.enterText(field('First name'), 'Abena Ama');
      await tap(tester, find.text('Review changes'));
      await tester.enterText(
        field('Reason for this change'),
        'Verified with parent',
      );
      await tester.pump();
      await tap(tester, find.text('Continue'));
      await tap(tester, find.byType(ApproverFormField<int>));
      await tap(tester, find.widgetWithText(RadioListTile<int>, 'Admin Two'));
      await tap(tester, find.text('Submit for approval'));
      expect(school.saves['S1']?['approverId'], 2);
      expect(
        school.sessionRequests.any(
          (url) => url.endsWith('/session1/students/S1/record-changes'),
        ),
        isTrue,
      );
      await tap(tester, find.text('End session'));
      expect(verification, findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(school.endings.single['confirm'], isFalse);
    },
  );

  testWidgets(
    'Parent session expires on a narrow screen without confirming or logging in',
    (tester) async {
      final school = HouseholdMock()..remainingSeconds = 4;
      await start(tester, school, viaAdmissions: true, width: 405);
      await tap(tester, find.text('Family onboarding'));
      await tap(tester, find.text('Impersonate parent'));
      expect(find.text('Hello, Akosua'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(school.endings.single['confirm'], isFalse);
      expect(find.text('Impersonating Akosua Sarpong'), findsNothing);
      expect(find.text('Family onboarding'), findsOneWidget);
    },
  );

  testWidgets(
    'Admissions opens Family onboarding directly and supports household assistance',
    (tester) async {
      final school = HouseholdMock();
      await start(tester, school, viaAdmissions: true);
      expect(find.text('Import existing students'), findsOneWidget);
      expect(find.text('Start Admission'), findsOneWidget);
      expect(school.loads, 0);
      await tap(tester, find.text('Family onboarding'));
      expect(find.widgetWithText(AppBar, 'Family onboarding'), findsOneWidget);
      expect(find.text('Akosua Sarpong'), findsOneWidget);
      expect(school.importedOnly, isTrue);
      await tap(tester, find.text('Awaiting confirmation (1)'));
      await tap(tester, find.text('Akosua Sarpong'));
      await tap(tester, find.text('Assist household'));
      await tap(tester, find.text('By phone'));
      await tap(tester, find.text('School office').last);
      expect(find.text('Review family details'), findsNothing);
      expect(find.text('View family queries'), findsNothing);
      await tap(tester, find.text('End session'));
      expect(find.text('Akosua Sarpong · School office'), findsOneWidget);
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      await tap(tester, verification);
      await tap(tester, find.text('Back'));
      expect(find.text('Assisting Akosua Sarpong'), findsOneWidget);
      expect(school.endings, isEmpty);
      await leaveUnchecked(tester);
      expect(school.endings.single, {
        'guardianId': 'G1',
        'channel': 'OFFICE',
        'confirm': false,
      });
      expect(school.saves, isEmpty);
      expect(find.text('Awaiting confirmation (1)'), findsOneWidget);
      expect(school.loads, 2);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Admissions'), findsOneWidget);
      expect(find.text('Family onboarding'), findsOneWidget);
    },
  );

  testWidgets(
    'Only an explicit check confirms a family and refreshes the list',
    (tester) async {
      final school = HouseholdMock();
      for (final m in school.members) {
        m['complete'] = true;
      }
      await start(tester, school, viaAdmissions: true);
      await tap(tester, find.text('Family onboarding'));
      await tap(tester, find.text('Impersonate parent'));
      await tap(tester, find.text('Review family confirmation'));
      await tap(tester, verification);
      await tap(tester, find.text('School office'));
      await tap(tester, find.text('Confirm family and end session'));
      expect(school.endings.single, {
        'guardianId': 'G1',
        'channel': 'OFFICE',
        'confirm': true,
        'studentIds': ['S1', 'S2'],
      });
      expect(school.saves, isEmpty);
      expect(find.text('Awaiting confirmation (0)'), findsOneWidget);
      expect(find.text('Family confirmed'), findsOneWidget);
      expect(find.text('Complete'), findsNWidgets(2));
      expect(find.text('Invitation needed'), findsOneWidget);
      expect(find.text('Never'), findsOneWidget);

      await tap(tester, find.text('Impersonate parent'));
      await tap(tester, find.text('End session'));
      expect(find.text('Review family confirmation'), findsNothing);
      expect(verification, findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(school.endings.last['confirm'], isFalse);
      expect(find.text('Family confirmed'), findsOneWidget);
    },
  );

  testWidgets(
    'Ending impersonation directly never confirms a family, even after a review conflict',
    (tester) async {
      final school = HouseholdMock()..rejectConfirmation = true;
      await start(tester, school);
      await tap(tester, find.text('Impersonate parent'));
      expect(find.byType(AlertDialog), findsNothing);
      await tap(tester, find.text('Review family confirmation'));
      await tap(tester, verification);
      await tap(tester, find.text('Confirm family and end session'));
      expect(find.textContaining('saved draft'), findsOneWidget);
      await tap(tester, verification);
      await tap(tester, find.text('End session'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(school.endings.last['confirm'], isFalse);
      expect(school.confirmed, isFalse);
      expect(find.text('Impersonating Akosua Sarpong'), findsNothing);
    },
  );

  testWidgets(
    'A conflict keeps the session open and staff can leave unconfirmed',
    (tester) async {
      final school = HouseholdMock()..rejectConfirmation = true;
      await start(tester, school);
      await tap(tester, find.text('Akosua Sarpong'));
      await tap(tester, find.text('Assist household'));
      await tap(tester, find.byIcon(Icons.arrow_back_rounded).first);
      expect(find.text('End assistance session?'), findsOneWidget);
      expect(find.text('Akosua Sarpong · By phone'), findsOneWidget);
      await tap(tester, verification);
      await tap(tester, endButton);
      expect(find.textContaining('saved draft'), findsOneWidget);
      expect(school.confirmed, isFalse);
      expect(school.loads, 1);
      await tap(tester, verification);
      await tap(tester, endButton);
      expect(school.endings.last['confirm'], isFalse);
      expect(school.loads, 2);
      expect(school.confirmed, isFalse);
    },
  );

  testWidgets(
    'A household outside the register has no confirmation requirement',
    (tester) async {
      final school = HouseholdMock()..imported = false;
      await start(tester, school);
      await tap(tester, find.text('Akosua Sarpong'));
      await tap(tester, find.text('Assist household'));
      await tap(tester, find.text('End session'));
      expect(verification, findsNothing);
      await tap(tester, endButton);
      expect(school.endings.single['confirm'], isFalse);
    },
  );

  testWidgets(
    'Parent queries can be resolved independently of ending assistance',
    (tester) async {
      final school = HouseholdMock()
        ..confirmed = true
        ..hasDispute = true;
      await start(tester, school);
      await tap(tester, find.text('Akosua Sarpong'));
      await tap(tester, find.text('View family queries'));
      expect(find.text('Household review'), findsNothing);
      expect(find.text('Confirm your family details'), findsNothing);
      await tap(tester, find.text('Please check my payment'));
      await tester.enterText(
        field('Resolution'),
        'Payment checked with bursar.',
      );
      await tap(tester, find.text('Record resolution'));
      expect(school.saves['resolution'], {
        'childId': 'S1',
        'category': 'BALANCE',
        'note': 'Payment checked with bursar.',
      });
      expect(find.text('No outstanding queries.'), findsOneWidget);
      await tap(tester, find.text('Close'));
      expect(find.text('View family queries'), findsNothing);
      expect(school.endings, isEmpty);
    },
  );

  testWidgets('Admissions keeps onboarding available on narrow screens', (
    tester,
  ) async {
    final school = HouseholdMock();
    await start(tester, school, viaAdmissions: true, width: 405);
    await tap(tester, find.text('Family onboarding'));
    expect(school.importedOnly, isTrue);
    expect(find.text('Impersonate parent'), findsOneWidget);
  });

  testWidgets('An impersonating manager can only view admissions', (
    tester,
  ) async {
    final school = HouseholdMock();
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient(school.send),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: SchoolAdminImpersonationScope(
          child: Scaffold(
            body: AdmissionsScreen(
              api: api,
              customSchoolId: 'MAPLE',
              canImport: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Admissions'), findsOneWidget);
    expect(find.text('Start Admission'), findsNothing);
    expect(find.text('Import existing students'), findsNothing);
    expect(find.text('Family onboarding'), findsNothing);
    expect(school.saves, isEmpty);
  });

  testWidgets('Admissions restricts family access to import roles', (
    tester,
  ) async {
    final school = HouseholdMock();
    await start(tester, school, viaAdmissions: true, canImport: false);
    expect(find.text('Start Admission'), findsOneWidget);
    expect(find.text('Import existing students'), findsNothing);
    expect(find.text('Family onboarding'), findsNothing);
    expect(school.loads, 0);
  });

  testWidgets(
    'Household opens the full guardian and student editors, then refreshes saved statuses',
    (tester) async {
      final school = HouseholdMock();
      await start(tester, school);
      expect(find.text('Incomplete'), findsNWidgets(2));
      expect(find.text('Invitation needed'), findsOneWidget);
      await tap(tester, find.text('Akosua Sarpong'));
      expect(find.text('Household dashboard'), findsOneWidget);
      expect(find.text('Add child'), findsOneWidget);
      expect(find.text('Add guardian'), findsOneWidget);
      expect(find.text('Incomplete'), findsNWidgets(3));
      expect(find.text('0 of 2 complete'), findsOneWidget);
      expect(find.textContaining('Home language'), findsNothing);
      await tap(tester, find.text('Assist household'));
      expect(find.text('Assisting Akosua Sarpong'), findsOneWidget);
      expect(find.text('Add child'), findsNothing);
      expect(find.text('Incomplete'), findsNWidgets(3));
      expect(find.textContaining('Home language'), findsNothing);
      expect(find.textContaining('Contact method'), findsNothing);
      expect(find.textContaining('Residential area'), findsNothing);
      expect(find.text('Review family details'), findsNothing);
      await tap(tester, find.text('By phone'));
      await tap(tester, find.text('School office').last);
      await tap(tester, action('G1', 'Complete profile'));
      expect(find.text('Edit Guardian'), findsOneWidget);
      expect(find.text('PARENT PORTAL INVITATION'), findsNothing);
      expect(find.text('Akosua'), findsOneWidget);
      expect(find.byKey(const Key('admission-drawer-step-4')), findsOneWidget);
      await tap(tester, find.byKey(const Key('admission-drawer-step-1')));
      expect(find.text('0244000000'), findsOneWidget);
      final email = field('Primary email address');
      await tester.enterText(email, 'akosua@example.test');
      await tap(tester, find.text('Save changes'));
      expect(school.saves['G1']?['email'], 'akosua@example.test');
      expect(find.text('1 of 1 complete'), findsOneWidget);
      expect(action('G1', 'Edit profile'), findsOneWidget);

      // A change applied by the reviewer is reflected as soon as we return.
      for (final id in ['S1', 'S2']) {
        await tap(
          tester,
          id == 'S1'
              ? action(id, 'Complete profile')
              : find.byKey(ValueKey('assist-$id')),
        );
        expect(find.text('Edit Student'), findsOneWidget);
        expect(find.text(id == 'S1' ? 'Abena' : 'Kwesi'), findsOneWidget);
        expect(
          find.textContaining('To change class or section'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('admission-drawer-step-5')),
          findsOneWidget,
        );
        expect(find.text('Review changes'), findsOneWidget);
        final member = school.members.firstWhere((m) => m['id'] == id);
        member['complete'] = true;
        await tap(tester, find.byIcon(Icons.close_rounded).last);
        expect(
          find.text(id == 'S1' ? '1 of 2 complete' : '2 of 2 complete'),
          findsOneWidget,
        );
      }
      await leaveUnchecked(tester);
      expect(school.loads, 2);
      expect(find.text('Complete'), findsNWidgets(2));
      expect(find.text('Invitation needed'), findsOneWidget);
      expect(find.text('Never'), findsOneWidget);
      await tap(tester, find.text('Akosua Sarpong'));
      expect(find.text('Complete'), findsNWidgets(3));
      expect(find.text('Incomplete'), findsNothing);
      expect(find.text('2 of 2 complete'), findsOneWidget);
      expect(find.text('1 of 1 complete'), findsOneWidget);
      expect(find.textContaining('Residential area'), findsNothing);
      expect(find.text('View profile'), findsOneWidget);
      await tap(tester, find.text('Assist household'));
      expect(find.text('By phone'), findsOneWidget);
      await tap(tester, action('G1', 'Edit profile'));
      expect(find.text('Edit Guardian'), findsOneWidget);
      await tap(tester, find.byKey(const Key('admission-drawer-step-4')));
      await tap(tester, find.text('Farmer'));
      await tap(tester, find.text('Save changes'));
      expect(school.saves['occupation']?['occupations'], ['Nurse', 'Farmer']);
      expect(find.text('Edit Guardian'), findsNothing);
      await leaveUnchecked(tester);
    },
  );

  testWidgets(
    'Active child edits follow the regular approval flow and keep the current status until approved',
    (tester) async {
      final school = HouseholdMock();
      await start(tester, school);
      await tap(tester, find.text('Akosua Sarpong'));
      await tap(tester, find.text('Assist household'));
      await tap(tester, action('S1', 'Complete profile'));
      await tester.enterText(field('First name'), 'Abena Ama');
      await tap(tester, find.text('Review changes'));
      await tester.enterText(
        field('Reason for this change'),
        'Verified with parent',
      );
      await tester.pump();
      await tap(tester, find.text('Continue'));
      await tap(tester, find.byType(ApproverFormField<int>));
      await tap(tester, find.widgetWithText(RadioListTile<int>, 'Admin Two'));
      await tap(tester, find.text('Submit for approval'));
      final change = school.saves['S1']!;
      expect(change['approverId'], 2);
      expect(change['baseVersion'], 'v1');
      expect(change['sections']['basic']['firstName'], 'Abena Ama');
      expect(change['sections']['basic'], isNot(contains('streamId')));
      expect(find.text('0 of 2 complete'), findsOneWidget);
      expect(action('S1', 'Complete profile'), findsOneWidget);
      expect(find.text('Assisting Akosua Sarpong'), findsOneWidget);
    },
  );

  testWidgets(
    'Compact list opens a prefilled form, blocks a moved student and writes nothing on cancel',
    (tester) async {
      final school = HouseholdMock();
      await start(tester, school, width: 405);
      await tap(tester, find.text('Akosua Sarpong'));
      await tap(tester, find.text('Assist household'));
      await tap(tester, find.byKey(const ValueKey('assist-S1')));
      expect(find.text('Edit Student'), findsOneWidget);
      await tap(tester, find.byIcon(Icons.close_rounded).last);
      school.moved = true;
      await tap(tester, action('S2', 'Complete profile'));
      expect(
        find.textContaining('no longer active in this household'),
        findsOneWidget,
      );
      expect(find.text('Edit Student'), findsNothing);
      await leaveUnchecked(tester);
      expect(find.text('Incomplete'), findsNWidgets(2));
      expect(school.saves, isEmpty);
    },
  );

  testWidgets('Portal status communicates the pending step', (tester) async {
    for (final stage in {
      'FIRST_LOGIN_PENDING': 'First login pending',
      'PASSWORD_PENDING': 'Password setup pending',
      'ACTIVE': 'Active',
    }.entries) {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PortalStage(stage.key))),
      );
      expect(find.text(stage.value), findsOneWidget);
    }
  });
}
