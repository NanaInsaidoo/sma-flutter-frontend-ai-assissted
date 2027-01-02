import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/audit/data/audit_api_client.dart';
import 'package:school_management_app/src/audit/presentation/audit_activity_screen.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  test('audit client sends server-side filters and parses snapshots', () async {
    Uri? requested;
    final client = MockClient((request) async {
      requested = request.url;
      return http.Response(
        jsonEncode({
          'logs': [_record],
          'totalElements': 1,
          'totalPages': 1,
          'currentPage': 0,
          'pageSize': 20,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final api = AuditApiClient(accessToken: 'token', client: client);

    final page = await api.getAuditLogs(
      search: 'Nana',
      actionType: 'DELETE',
      startDate: DateTime(2026, 8, 1),
      endDate: DateTime(2026, 8, 31, 23, 59),
      scopeKey: 'school:SCHOOL-A',
    );

    expect(requested?.queryParameters['search'], 'Nana');
    expect(requested?.queryParameters['actionType'], 'DELETE');
    expect(requested?.queryParameters['startDate'], startsWith('2026-08-01'));
    expect(requested?.queryParameters['scopeKey'], 'school:SCHOOL-A');
    expect(page.logs.single.subjectName, 'Nana Boateng');
    expect(page.logs.single.actorName, 'Eric GoM');
  });

  testWidgets('parent activity opens the matching session, including pending changes', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const session = '1ebf5173-f04f-46ba-a7da-6457c2a24370';
    final row = {
      ..._record,
      'customSchoolId': 'MAPLE',
      'subjectUsername': 'G1',
      'subjectDisplayName': 'Akosua Sarpong',
      'performedByDisplayName': 'Ama Mensah',
      'actionType': 'PARENT_IMPERSONATION',
      'description': 'Submitted student changes for approval',
      'metadata': jsonEncode({
        'Session': session, 'Household': 'Sarpong Household',
        'Proposed fields': 'Date of birth', 'Outcome': 'Pending approval',
        'Change request': '57', 'Approver': 'Nana'
      })
    };
    Uri? request;
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/scopes')) {
        return http.Response('[{"value":"school:MAPLE","type":"SCHOOL","label":"Maple Academy"}]', 200);
      }
      if (req.url.path.endsWith('/statistics')) return http.Response('{}', 200);
      final timeline = req.url.queryParameters['search'] == session;
      if (timeline) request = req.url;
      return http.Response(jsonEncode({
        'logs': [
          row,
          if (timeline) ...[
            {...row, 'id': 40, 'description': 'Started parent session', 'metadata': jsonEncode({'Session':session})},
            {...row, 'id': 39, 'description': 'Unrelated session', 'metadata': '{"Session":"other"}'},
          ],
        ], 'totalPages':1,
      }), 200);
    });
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: Scaffold(
      body: AuditActivityScreen(repository: AuditApiClient(accessToken:'token', client: client)),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('audit-action-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parent impersonation').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submitted student changes for approval'));
    await tester.pumpAndSettle();
    expect(request?.queryParameters['scopeKey'], 'school:MAPLE');
    expect(request?.queryParameters['actionType'], 'PARENT_IMPERSONATION');
    expect(request?.queryParameters.containsKey('startDate'), isFalse);
    expect(find.text('Ama Mensah assisted Akosua Sarpong'), findsOneWidget);
    expect(find.text('Started parent session'), findsOneWidget);
    expect(find.text('Proposed fields · Date of birth'), findsOneWidget);
    expect(find.text('Outcome · Pending approval'), findsOneWidget);
    expect(find.text('Unrelated session'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('administrator can review and open audit activity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/scopes')) {
        return http.Response(
          jsonEncode([
            {
              'value': 'platform',
              'label': 'Platform activity',
              'type': 'PLATFORM',
            },
            {
              'value': 'all-schools',
              'label': 'All schools',
              'type': 'ALL_SCHOOLS',
            },
          ]),
          200,
        );
      }
      if (request.url.path.endsWith('/statistics')) {
        return http.Response(
          jsonEncode({
            'totalLogs': 24,
            'createCount': 7,
            'editCount': 8,
            'accessChangeCount': 5,
            'failedLoginCount': 2,
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'logs': [_record],
          'totalElements': 1,
          'totalPages': 1,
          'currentPage': 0,
          'pageSize': 20,
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AuditActivityScreen(
            repository: AuditApiClient(accessToken: 'token', client: client),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Audit & Activity'), findsOneWidget);
    expect(find.text('24'), findsOneWidget);
    expect(find.text('Nana Boateng'), findsOneWidget);
    expect(find.text('Eric GoM'), findsOneWidget);
    expect(find.text('Platform activity'), findsOneWidget);
    expect(
      find.text('Account permanently deleted after testing.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Account permanently deleted after testing.'));
    await tester.pumpAndSettle();

    expect(find.text('Recorded change details'), findsOneWidget);
    expect(find.text('Technical details'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets('audit records use readable cards on a phone viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/scopes')) {
        return http.Response(
          jsonEncode([
            {
              'value': 'platform',
              'label': 'Platform activity',
              'type': 'PLATFORM',
            },
          ]),
          200,
        );
      }
      if (request.url.path.endsWith('/statistics')) {
        return http.Response(
          jsonEncode({
            'totalLogs': 1,
            'createCount': 0,
            'editCount': 0,
            'accessChangeCount': 0,
            'failedLoginCount': 0,
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'logs': [_record],
          'totalElements': 1,
          'totalPages': 1,
          'currentPage': 0,
          'pageSize': 20,
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AuditActivityScreen(
            repository: AuditApiClient(accessToken: 'token', client: client),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('audit-mobile-row-41')), findsOneWidget);
    expect(find.byKey(const ValueKey('audit-log-table')), findsNothing);
    expect(find.text('Sort: Time'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('audit log uses compact raw columns and sorts the current page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/scopes')) {
        return http.Response(
          jsonEncode([
            {
              'value': 'platform',
              'label': 'Platform activity',
              'type': 'PLATFORM',
            },
            {
              'value': 'all-schools',
              'label': 'All schools',
              'type': 'ALL_SCHOOLS',
            },
          ]),
          200,
        );
      }
      if (request.url.path.endsWith('/statistics')) {
        return http.Response(
          jsonEncode({
            'totalLogs': 2,
            'createCount': 0,
            'editCount': 1,
            'accessChangeCount': 0,
            'failedLoginCount': 0,
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'logs': [_record, _otherRecord],
          'totalElements': 2,
          'totalPages': 1,
          'currentPage': 0,
          'pageSize': 20,
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AuditActivityScreen(
            repository: AuditApiClient(accessToken: 'token', client: client),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('audit-log-table')), findsOneWidget);
    for (final heading in [
      'TIME',
      'EVENT ID',
      'ACTION',
      'ACTOR',
      'TARGET',
      'SCOPE',
      'EVENT',
    ]) {
      expect(find.text(heading), findsOneWidget);
    }
    expect(find.text('#41'), findsOneWidget);
    expect(find.text('#42'), findsOneWidget);
    expect(find.text('DELETE'), findsOneWidget);
    expect(find.text('EDIT'), findsOneWidget);

    expect(
      tester.getTopLeft(find.text('EDIT')).dy,
      lessThan(tester.getTopLeft(find.text('DELETE')).dy),
    );
    await tester.ensureVisible(find.text('ACTION'));
    await tester.tap(find.text('ACTION'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('DELETE')).dy,
      lessThan(tester.getTopLeft(find.text('EDIT')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom date and time range is sent to the audit API', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Uri? lastAuditRequest;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/scopes')) {
        return http.Response(
          jsonEncode([
            {
              'value': 'school:SCHOOL-A',
              'label': 'Alpha Academy',
              'type': 'SCHOOL',
            },
          ]),
          200,
        );
      }
      if (request.url.path.endsWith('/statistics')) {
        return http.Response(
          jsonEncode({
            'totalLogs': 0,
            'createCount': 0,
            'editCount': 0,
            'accessChangeCount': 0,
            'failedLoginCount': 0,
          }),
          200,
        );
      }
      lastAuditRequest = request.url;
      return http.Response(
        jsonEncode({
          'logs': [],
          'totalElements': 0,
          'totalPages': 0,
          'currentPage': 0,
          'pageSize': 20,
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AuditActivityScreen(
            repository: AuditApiClient(accessToken: 'token', client: client),
            customRangePicker: (_, _, _) async => (
              DateTime(2026, 8, 20, 8, 15),
              DateTime(2026, 8, 22, 17, 45, 59),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('audit-period-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom range').last);
    await tester.pumpAndSettle();

    expect(lastAuditRequest?.queryParameters['scopeKey'], 'school:SCHOOL-A');
    expect(
      lastAuditRequest?.queryParameters['startDate'],
      '2026-08-20T08:15:00.000',
    );
    expect(
      lastAuditRequest?.queryParameters['endDate'],
      '2026-08-22T17:45:59.000',
    );
    expect(find.textContaining('Aug 20, 2026 at 8:15 AM'), findsOneWidget);
  });

  testWidgets('downloads only the selected audit records as CSV', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? downloadedFileName;
    String? downloadedContents;

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/scopes')) {
        return http.Response(
          jsonEncode([
            {
              'value': 'platform',
              'label': 'Platform activity',
              'type': 'PLATFORM',
            },
          ]),
          200,
        );
      }
      if (request.url.path.endsWith('/statistics')) {
        return http.Response(
          jsonEncode({
            'totalLogs': 2,
            'createCount': 0,
            'editCount': 0,
            'accessChangeCount': 0,
            'failedLoginCount': 0,
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'logs': [_record, _otherRecord],
          'totalElements': 2,
          'totalPages': 1,
          'currentPage': 0,
          'pageSize': 20,
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AuditActivityScreen(
            repository: AuditApiClient(accessToken: 'token', client: client),
            csvDownloader: (fileName, contents) async {
              downloadedFileName = fileName;
              downloadedContents = contents;
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Download selected (0)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('audit-select-41')));
    await tester.pump();

    expect(find.textContaining('1 selected'), findsOneWidget);
    expect(find.text('Download selected (1)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('audit-download-selected')));
    await tester.pumpAndSettle();

    expect(downloadedFileName, startsWith('audit_activity_selected_'));
    expect(downloadedFileName, endsWith('.csv'));
    expect(downloadedContents, contains('Nana Boateng'));
    expect(downloadedContents, contains('Eric GoM'));
    expect(
      downloadedContents,
      contains('Account permanently deleted after testing.'),
    );
    expect(downloadedContents, isNot(contains('Yaw Mensah')));
    expect(find.text('1 selected audit record downloaded.'), findsOneWidget);
  });

  testWidgets('custom range dialog stays clear at a compact viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(525, 350);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/scopes')) {
        return http.Response(
          jsonEncode([
            {
              'value': 'platform',
              'label': 'Platform activity',
              'type': 'PLATFORM',
            },
          ]),
          200,
        );
      }
      if (request.url.path.endsWith('/statistics')) {
        return http.Response(
          jsonEncode({
            'totalLogs': 1,
            'createCount': 0,
            'editCount': 0,
            'accessChangeCount': 0,
            'failedLoginCount': 0,
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'logs': [_record],
          'totalElements': 1,
          'totalPages': 1,
          'currentPage': 0,
          'pageSize': 20,
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AuditActivityScreen(
            repository: AuditApiClient(accessToken: 'token', client: client),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final period = find.byKey(const ValueKey('audit-period-filter'));
    await tester.ensureVisible(period);
    await tester.tap(period);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom range').last);
    await tester.pumpAndSettle();

    expect(find.text('Choose a date range'), findsOneWidget);
    expect(find.text('FROM'), findsOneWidget);
    expect(find.text('TO'), findsOneWidget);
    expect(find.text('Apply range'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

const _record = {
  'id': 41,
  'actionType': 'DELETE',
  'description': 'Account permanently deleted after testing.',
  'timestamp': '2026-08-22T09:30:00',
  'customSchoolId': 'platform',
  'subjectUserId': 17,
  'subjectUsername': 'nana.boateng',
  'subjectDisplayName': 'Nana Boateng',
  'subjectRole': 'ADMINISTRATOR',
  'performedByUserId': 3,
  'performedByUsername': 'eric.gom',
  'performedByDisplayName': 'Eric GoM',
  'ipAddress': '127.0.0.1',
  'userAgent': 'Test browser',
  'metadata': '{"reason":"duplicate test account"}',
};

const _otherRecord = {
  'id': 42,
  'actionType': 'EDIT',
  'description': 'Profile details updated.',
  'timestamp': '2026-08-22T09:45:00',
  'customSchoolId': 'platform',
  'subjectUserId': 18,
  'subjectUsername': 'yaw.mensah',
  'subjectDisplayName': 'Yaw Mensah',
  'subjectRole': 'ACCOUNT_MANAGER',
  'performedByUserId': 3,
  'performedByUsername': 'eric.gom',
  'performedByDisplayName': 'Eric GoM',
  'ipAddress': '127.0.0.1',
  'userAgent': 'Test browser',
  'metadata': '{"field":"phone"}',
};
