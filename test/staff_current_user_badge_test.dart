import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/staff/data/staff_api_client.dart';
import 'package:school_management_app/src/staff/presentation/staff_screen.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

Map<String, dynamic> _reference(
  int id,
  String name, {
  String relationship = 'Former supervisor',
  String duration = '3 years',
}) => {
  'id': id,
  'referenceName': name,
  'referenceJobTitle': 'Manager',
  'referenceOrganization': 'Example Company',
  'referencePhoneNumber': '+233241234567',
  'referenceEmail': 'ama@example.test',
  'relationshipToApplicant': relationship,
  'durationKnown': duration,
  'canBeContacted': true,
};

void main() {
  Future<void> pumpStaffDirectory(
    WidgetTester tester, {
    List<http.Request>? requests,
    String nanaAccountStatus = 'ACTIVE',
    bool includeResume = false,
    bool? requiresApproval,
    List<Map<String, dynamic>>? references,
    bool invitationSmsAvailable = false,
    String resendStatus = 'SENT',
  }) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = MockClient((request) async {
      requests?.add(request);
      if (request.url.path.endsWith('/invitation-delivery-options')) {
        return http.Response(
          jsonEncode({
            'smsAvailable': invitationSmsAvailable,
            'phoneNumber': '+233240000002',
            'email': 'nana@example.com',
            'dateOfBirthAvailable': true,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/invitations/invitation-7/resend-code')) {
        return http.Response(
          jsonEncode({
            'deliveryStatus': resendStatus,
            'deliveryChannel': jsonDecode(request.body)['deliveryChannel'],
            'maskedDestination': 'n***@example.com',
          }),
          200,
        );
      }
      const referencePath = '/staff-management/STAFF-7/employment-reference';
      if (references != null && request.url.path.endsWith(referencePath)) {
        expect(request.method, 'GET');
        return http.Response(jsonEncode(references), 200);
      }
      if (request.url.path.endsWith('/profile-changes/STAFF/7')) {
        final established = requiresApproval ?? (nanaAccountStatus == 'ACTIVE');
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'baseVersion': 'staff-v1',
              'requiresApproval': established,
              'approvers': [
                {'id': 5, 'name': 'Head Teacher'},
              ],
            }),
            200,
          );
        }
        expect(request.method, 'POST');
        if (established) {
          return http.Response('{"status":"PENDING_APPROVAL"}', 200);
        }
        final change = jsonDecode(request.body)['sections']['reference'];
        if (change['operation'] == 'remove') {
          references!.removeWhere((entry) => entry['id'] == change['id']);
        } else if (change['operation'] == 'add') {
          references!.add({'id': 90, ...change as Map<String, dynamic>});
        } else {
          final i = references!.indexWhere(
            (entry) => entry['id'] == change['id'],
          );
          references[i] = Map<String, dynamic>.from(change);
        }
        return http.Response('{"status":"APPLIED"}', 200);
      }
      if (request.url.path.endsWith('/api/lookup/departments')) {
        return http.Response(
          jsonEncode([
            {'id': 1, 'name': 'Academic'},
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.endsWith('/staff-authorisations/job-titles')) {
        return http.Response(
          jsonEncode([
            {
              'id': 10,
              'name': 'Teacher',
              'authority': {'name': 'Teacher', 'baseRole': 'CLASS_TEACHER'},
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.endsWith('/documents/DOC-7/download-url')) {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'downloadUrl':
                  'https://documents.example.test/signed/nana-resume.pdf',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/user-management/schools/')) {
        if (request.method == 'POST') {
          return http.Response(
            '{}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode([
            {
              'id': 4,
              'userName': 'adjoa.admin',
              'firstName': 'Adjoa',
              'lastName': 'Mensah',
              'email': 'adjoa@example.com',
              'phoneNumber': '0240000001',
              'userType': 'STAFF',
              'role': 'ADMINISTRATOR',
              'roles': ['ADMINISTRATOR'],
              'accountStatus': 'ACTIVE',
              'createdAt': '2026-08-01',
            },
            {
              'id': 7,
              'userName': 'nana.teacher',
              'firstName': 'Nana',
              'lastName': 'Boateng',
              'email': 'nana@example.com',
              'phoneNumber': '0240000002',
              'userType': 'STAFF',
              'role': 'CLASS_TEACHER',
              'roles': ['CLASS_TEACHER', 'SUBJECT_TEACHER'],
              'accountStatus': nanaAccountStatus,
              'createdAt': '2026-08-02',
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/staff-management/schools/')) {
        return http.Response(
          jsonEncode(
            includeResume ||
                    references != null ||
                    nanaAccountStatus == 'INVITED'
                ? [
                    {
                      'staffId': 'STAFF-7',
                      'userId': '7',
                      'position': 'Teacher',
                      'departmentName': 'Academic',
                      'employmentType': 'Permanent',
                      'startDate': '2026-08-02',
                      if (nanaAccountStatus == 'INVITED') ...{
                        'invitationToken': 'invitation-7',
                        'invitationStatus': 'CODE_SENT',
                        'invitationDeliveryStatus': 'SENT',
                      },
                      'resumeDocuments': [
                        if (includeResume)
                          {
                            'documentId': 'DOC-7',
                            'fileName': 'nana-resume.pdf',
                            'fileType': 'application/pdf',
                            'fileSize': 2048,
                            'status': 'ACTIVE',
                          },
                      ],
                    },
                  ]
                : const [],
          ),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StaffScreen(
            customSchoolId: 'SCH-001',
            currentUserId: 4,
            accessToken: 'test-token',
            apiClient: StaffApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('marks only the signed-in staff member as Me', (tester) async {
    await pumpStaffDirectory(tester);

    expect(find.text('Adjoa Mensah'), findsOneWidget);
    expect(find.text('Nana Boateng'), findsOneWidget);
    expect(find.byKey(const ValueKey('current-staff-user-badge')), findsOne);
    expect(find.text('Me'), findsOneWidget);
    expect(find.text('Teacher'), findsOneWidget);
    expect(find.text('Class Teacher'), findsNothing);
    expect(find.text('Subject Teacher'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('staff-list-count')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('staff-onboarding-count')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('requires a password change for one selected staff account', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await pumpStaffDirectory(tester, requests: requests);

    await tester.tap(find.text('Nana Boateng'));
    await tester.pumpAndSettle();
    expect(find.text('Account controls'), findsNothing);
    expect(find.text('Account actions'), findsOneWidget);
    await tester.tap(find.text('Account actions'));
    await tester.pumpAndSettle();
    expect(find.text('Require password change'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('staff-require-password-change-7')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Require password change?'), findsOneWidget);
    expect(
      find.textContaining('signed out of all current sessions'),
      findsOneWidget,
    );
    await tester.tap(find.text('Require change'));
    await tester.pumpAndSettle();

    expect(
      requests.where(
        (request) =>
            request.method == 'POST' &&
            request.url.path.endsWith('/users/7/reset-password'),
      ),
      hasLength(1),
    );
    expect(
      find.text('Password change required. Current sessions signed out.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reviewing staff receives approve and reject controls', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await pumpStaffDirectory(
      tester,
      requests: requests,
      nanaAccountStatus: 'PENDING_REVIEW',
    );

    await tester.tap(find.text('Onboarding'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nana Boateng'));
    await tester.pumpAndSettle();

    expect(find.text('Account controls'), findsNothing);
    expect(find.text('Account actions'), findsOneWidget);
    await tester.tap(find.text('Account actions'));
    await tester.pumpAndSettle();
    expect(find.text('Approve account'), findsOneWidget);
    expect(find.text('Reject account'), findsOneWidget);
    await tester.tap(find.text('Approve account'));
    await tester.pumpAndSettle();
    expect(find.text('Approve staff account?'), findsOneWidget);
    await tester.tap(find.text('Approve account').last);
    await tester.pumpAndSettle();

    expect(
      requests.where(
        (request) =>
            request.method == 'POST' &&
            request.url.path.endsWith('/users/7/approve'),
      ),
      hasLength(1),
    );
    expect(find.text('Staff account approved.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff onboarding offers one Teacher access role', (
    tester,
  ) async {
    await pumpStaffDirectory(tester);

    await tester.tap(find.text('Add staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add manually'));
    await tester.pumpAndSettle();

    expect(find.text('Teacher'), findsWidgets);
    expect(find.text('Class teacher'), findsNothing);
    expect(find.text('Subject teacher'), findsNothing);
    expect(find.byKey(const Key('staff-job-title')), findsOneWidget);

    Finder textField(String label) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == label,
    );
    await tester.enterText(textField('First name *'), 'Ama');
    await tester.enterText(textField('Last name *'), 'Boateng');
    await tester.enterText(textField('Phone *'), '0240000004');
    await tester.tap(textField('Date of birth *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('staff-job-title')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Teacher').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Additional or individual access can be assigned safely',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Employment status'), findsNothing);
    expect(find.text('Employment type (optional)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final smsAvailable in [true, false]) {
    testWidgets(
      'resending displays the actual contact and chooses the available channel: SMS=$smsAvailable',
      (tester) async {
        final requests = <http.Request>[];
        await pumpStaffDirectory(
          tester,
          nanaAccountStatus: 'INVITED',
          invitationSmsAvailable: smsAvailable,
          resendStatus: smsAvailable ? 'SENT' : 'FAILED',
          requests: requests,
        );
        await tester.tap(find.text('Onboarding'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Nana Boateng'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Account actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Resend invitation'));
        await tester.pumpAndSettle();
        expect(find.text('Resend activation code'), findsOneWidget);
        expect(find.text('+233240000002'), findsOneWidget);
        expect(find.text('nana@example.com'), findsWidgets);
        final sms = find.widgetWithText(RadioListTile<String>, 'Phone (SMS)');
        expect(
          tester.widget<RadioListTile<String>>(sms).groupValue,
          smsAvailable ? 'SMS' : 'EMAIL',
        );
        if (smsAvailable) {
          await tester.tap(find.text('Email').last);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Resend code'));
        await tester.pumpAndSettle();
        final resend = requests.singleWhere(
          (request) => request.url.path.endsWith(
            '/invitations/invitation-7/resend-code',
          ),
        );
        expect(jsonDecode(resend.body), {'deliveryChannel': 'EMAIL'});
        expect(
          find.text(
            smsAvailable
                ? 'Activation code sent to n***@example.com.'
                : 'The activation code could not be delivered. You can try again.',
          ),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('staff status badges hug their labels in table columns', (
    tester,
  ) async {
    await pumpStaffDirectory(tester);

    final badges = find.byKey(const ValueKey('staff-soft-badge-Active'));
    expect(badges, findsNWidgets(2));
    for (final element in badges.evaluate()) {
      final badge = find.byWidget(element.widget);
      final label = find.descendant(of: badge, matching: find.text('Active'));
      expect(
        tester.getSize(badge).width,
        closeTo(tester.getSize(label).width + 20, .1),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff table sorts by a selected column in both directions', (
    tester,
  ) async {
    await pumpStaffDirectory(tester);

    expect(
      tester.getTopLeft(find.text('Adjoa Mensah')).dy,
      lessThan(tester.getTopLeft(find.text('Nana Boateng')).dy),
    );

    await tester.tap(find.byKey(const ValueKey('staff-sort-name')));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('Nana Boateng')).dy,
      lessThan(tester.getTopLeft(find.text('Adjoa Mensah')).dy),
    );
    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('staff-sort-name')));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('Adjoa Mensah')).dy,
      lessThan(tester.getTopLeft(find.text('Nana Boateng')).dy),
    );
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff table remains readable with horizontal scrolling', (
    tester,
  ) async {
    await pumpStaffDirectory(tester);
    tester.view.physicalSize = const Size(760, 900);
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      ),
      findsOneWidget,
    );
    expect(find.text('Adjoa Mensah'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff profile and account controls reflow on a compact page', (
    tester,
  ) async {
    await pumpStaffDirectory(tester);
    tester.view.physicalSize = const Size(760, 900);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nana Boateng'));
    await tester.pumpAndSettle();

    expect(find.text('Account controls'), findsNothing);
    expect(find.text('Account actions'), findsOneWidget);
    await tester.tap(find.text('Account actions'));
    await tester.pumpAndSettle();
    expect(find.text('Require password change'), findsOneWidget);
    expect(find.text('Suspend account'), findsOneWidget);
    expect(find.text('Deactivate and archive'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'documents contain files only and account events stay in history',
    (tester) async {
      await pumpStaffDirectory(tester);

      await tester.tap(find.text('Nana Boateng'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Documents'));
      await tester.pumpAndSettle();

      expect(find.text('Documents'), findsWidgets);
      expect(find.text('No documents uploaded'), findsOneWidget);
      expect(find.text('Login setup complete'), findsNothing);
      expect(find.text('Employment onboarding saved'), findsNothing);
      expect(find.text('Resume uploaded'), findsNothing);
      expect(find.text('Verified'), findsNothing);

      await tester.tap(find.text('Account history'));
      await tester.pumpAndSettle();

      expect(find.text('No account history yet'), findsOneWidget);
      expect(
        find.textContaining('Role, access, suspension, reactivation'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('staff documents provide secure view and download actions', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await pumpStaffDirectory(tester, requests: requests, includeResume: true);

    await tester.tap(find.text('Nana Boateng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Documents'));
    await tester.pumpAndSettle();

    expect(find.text('nana-resume.pdf'), findsOneWidget);
    expect(find.text('2.0 KB · active'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('staff-document-view-DOC-7')));
    await tester.pumpAndSettle();
    expect(
      requests.where(
        (request) =>
            request.url.path.endsWith('/documents/DOC-7/download-url') &&
            request.url.queryParameters['download'] == 'false',
      ),
      hasLength(1),
    );

    await tester.tap(
      find.byKey(const ValueKey('staff-document-download-DOC-7')),
    );
    await tester.pumpAndSettle();
    expect(
      requests.where(
        (request) =>
            request.url.path.endsWith('/documents/DOC-7/download-url') &&
            request.url.queryParameters['download'] == 'true',
      ),
      hasLength(1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'staff edits and reference removals stay pending in the profile',
    (tester) async {
      final requests = <http.Request>[];
      final references = [_reference(12, 'Ama Mensah')];
      await pumpStaffDirectory(
        tester,
        requests: requests,
        references: references,
      );
      await tester.tap(find.text('Nana Boateng'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'First name'),
        'Esi',
      );
      await tester.tap(find.text('Submit for approval'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a reason for this change.'), findsOneWidget);
      Future<void> submit() async {
        final reason = find.byKey(const Key('staff-edit-reason'));
        await tester.ensureVisible(reason);
        await tester.pumpAndSettle();
        await tester.tap(reason);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Staff request').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Submit for approval'));
        await tester.pumpAndSettle();
      }

      await submit();
      expect(find.text('Esi Boateng'), findsNothing);
      await tester.tap(find.text('References'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('staff-reference-actions-12')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove reference'));
      await tester.pumpAndSettle();
      await submit();
      expect(find.text('Ama Mensah'), findsOneWidget);
      final writes = requests.where((r) => r.method != 'GET').toList();
      expect(writes, hasLength(2));
      for (final write in writes) {
        expect(write.url.path, endsWith('/profile-changes/STAFF/7'));
        expect(jsonDecode(write.body)['reason'], 'STAFF_REQUEST');
        expect(jsonDecode(write.body)['approverId'], 5);
      }
      expect(
        jsonDecode(writes.first.body)['sections']['profile']['firstName'],
        'Esi',
      );
      expect(jsonDecode(writes.last.body)['sections']['reference'], {
        'id': 12,
        'operation': 'remove',
      });
    },
  );

  testWidgets(
    'onboarding references can be viewed, edited, added and removed',
    (tester) async {
      final requests = <http.Request>[];
      final references = [
        _reference(
          12,
          'Ama Mensah',
          relationship: 'Former team lead',
          duration: '3 and a half years',
        ),
      ];
      await pumpStaffDirectory(
        tester,
        requests: requests,
        requiresApproval: false,
        references: references,
      );

      expect(
        requests.any(
          (request) => request.url.path.contains('/employment-reference'),
        ),
        isFalse,
      );
      await tester.tap(find.text('Nana Boateng'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('References'));
      await tester.pumpAndSettle();
      expect(find.text('Employment references (1)'), findsOneWidget);
      expect(find.text('Ama Mensah'), findsOneWidget);
      expect(find.text('Former team lead'), findsOneWidget);
      expect(find.text('3 and a half years'), findsOneWidget);
      expect(find.text('ama@example.test'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('staff-reference-actions-12')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit reference'));
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      Finder field(String label) => find.descendant(
        of: dialog,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == label,
        ),
      );
      Finder dialogText(String text) =>
          find.descendant(of: dialog, matching: find.text(text));
      expect(
        tester
            .widget<TextField>(field('Relationship details (optional)'))
            .controller
            ?.text,
        'Former team lead',
      );
      expect(dialogText('3 and a half years'), findsOneWidget);
      await tester.enterText(field('Full name *'), 'Ama Boateng');
      await tester.tap(dialogText('Save reference'));
      await tester.pumpAndSettle();
      expect(find.text('Ama Boateng'), findsOneWidget);
      expect(find.text('Ama Mensah'), findsNothing);
      expect(references.single['relationshipToApplicant'], 'Former team lead');
      expect(references.single['durationKnown'], '3 and a half years');

      await tester.tap(find.text('Add reference'));
      await tester.pumpAndSettle();
      await tester.tap(dialogText('Save reference'));
      await tester.pumpAndSettle();
      expect(dialogText('Full name is required.'), findsOneWidget);
      expect(references, hasLength(1));
      await tester.enterText(field('Full name *'), 'Kofi Mensah');
      await tester.enterText(field('Job title *'), 'Manager');
      await tester.enterText(field('Organization *'), 'Example Company');
      await tester.enterText(field('Phone *'), '+233241234567');
      await tester.enterText(field('Email *'), 'kofi@example.test');
      final relationship = find.byKey(
        const ValueKey('reference-relationship-0'),
      );
      await tester.ensureVisible(relationship);
      await tester.tap(relationship);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Former supervisor').last);
      await tester.pumpAndSettle();
      final duration = find.byKey(const ValueKey('reference-duration-0'));
      await tester.ensureVisible(duration);
      await tester.tap(duration);
      await tester.pumpAndSettle();
      await tester.tap(find.text('3 years').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(dialogText('No'));
      await tester.tap(dialogText('No'));
      await tester.pumpAndSettle();
      await tester.tap(dialogText('Save reference'));
      await tester.pumpAndSettle();
      expect(find.text('Employment references (2)'), findsOneWidget);
      expect(find.text('Kofi Mensah'), findsOneWidget);
      expect(references.last['canBeContacted'], isFalse);

      await tester.tap(
        find.byKey(const ValueKey('staff-reference-actions-12')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove reference'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Ama Boateng'), findsNothing);
      expect(find.text('Employment references (1)'), findsOneWidget);
      expect(find.text('Kofi Mensah'), findsOneWidget);
      final mutations = requests.where(
        (request) =>
            request.url.path.contains('/profile-changes/') &&
            request.method == 'POST',
      );
      expect(
        mutations.map(
          (r) => jsonDecode(r.body)['sections']['reference']['operation'],
        ),
        ['edit', 'add', 'remove'],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'staff profile allows no references and retains the five reference cap',
    (tester) async {
      final references = [
        for (var index = 1; index <= 5; index++)
          _reference(index, 'Reference $index'),
      ];
      await pumpStaffDirectory(
        tester,
        references: references,
        requiresApproval: false,
      );
      await tester.tap(find.text('Nana Boateng'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('References'));
      await tester.pumpAndSettle();
      final addReference = find
          .ancestor(
            of: find.text('Add reference'),
            matching: find.byWidgetPredicate(
              (widget) => widget is FilledButton,
            ),
          )
          .first;
      expect(find.text('Employment references (5)'), findsOneWidget);
      expect(tester.widget<FilledButton>(addReference).onPressed, isNull);

      for (var index = 1; index <= 5; index++) {
        final actions = find.byKey(ValueKey('staff-reference-actions-$index'));
        await tester.ensureVisible(actions);
        await tester.tap(actions);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove reference'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
      }
      expect(find.text('No employment references'), findsOneWidget);
      expect(tester.widget<FilledButton>(addReference).onPressed, isNotNull);
      expect(references, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('managing a subject-only teacher preserves technical access', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? savedRoles;
    final client = MockClient((request) async {
      if (request.method == 'PUT' && request.url.path.endsWith('/users/7')) {
        savedRoles = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'id': 7,
            'userName': 'kwame.teacher',
            'firstName': 'Kwame',
            'lastName': 'Mensah',
            'role': savedRoles!['role'],
            'roles': savedRoles!['roles'],
            'accountStatus': 'ACTIVE',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/user-management/schools/')) {
        return http.Response(
          jsonEncode([
            {
              'id': 7,
              'userName': 'kwame.teacher',
              'firstName': 'Kwame',
              'lastName': 'Mensah',
              'email': 'kwame@example.com',
              'phoneNumber': '0240000003',
              'userType': 'STAFF',
              'role': 'SUBJECT_TEACHER',
              'roles': ['SUBJECT_TEACHER'],
              'accountStatus': 'ACTIVE',
              'createdAt': '2026-08-03',
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/staff-management/schools/')) {
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StaffScreen(
            customSchoolId: 'SCH-001',
            currentUserId: 4,
            accessToken: 'test-token',
            apiClient: StaffApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Teacher'), findsOneWidget);
    await tester.tap(find.text('Kwame Mensah'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage roles'));
    await tester.pumpAndSettle();

    expect(find.text('Owner / Proprietor'), findsWidgets);
    expect(find.text('Teacher'), findsWidgets);
    expect(
      find.textContaining('subject assignments managed automatically'),
      findsOneWidget,
    );
    await tester.tap(find.text('Save roles'));
    await tester.pumpAndSettle();

    expect(savedRoles?['role'], 'SUBJECT_TEACHER');
    expect(savedRoles?['roles'], ['SUBJECT_TEACHER']);
    expect(tester.takeException(), isNull);
  });
}
