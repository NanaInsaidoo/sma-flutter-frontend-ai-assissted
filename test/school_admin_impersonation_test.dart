import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/common/impersonation_bar.dart';
import 'package:school_management_app/src/platform/data/live_platform_repository.dart';
import 'package:school_management_app/src/platform/domain/platform_models.dart';
import 'package:school_management_app/src/platform/presentation/platform_admin_shell.dart';
import 'package:school_management_app/src/platform/presentation/school_admin_impersonation_screen.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

import 'support/fake_platform_repository.dart';

void main() {
  for (final role in PlatformRole.values) {
    testWidgets('${role.label} has sidebar and approved school entry points', (
      tester,
    ) async {
      _resize(tester, 1450);
      ManagedSchool? selected;
      var opened = 0;
      const snapshot = AccountManagerSnapshot(
        managerName: 'Esi',
        schools: [_school],
        accountManagers: 0,
        pendingApprovals: 0,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PlatformAdminShell(
            role: role,
            userDisplayName: 'Esi',
            accessToken: 'preview',
            repository: FakePlatformRepository(),
            dashboardFuture: Future.value(snapshot),
            cachedDashboard: snapshot,
            onRefreshAccessToken: () async => null,
            onRefreshDashboard: () {},
            initialPage: PlatformPage.schools,
            createSchool: false,
            resumeOnboarding: false,
            schoolCode: _school.code,
            basePath: '/account-manager',
            onNavigatePath: (_) {},
            onOpenSchoolAdministrator: ([school]) {
              opened++;
              selected = school;
            },
            onLogout: () {},
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final button = find.text('Impersonate school admin');
      expect(button, findsNWidgets(2));
      await tester.tap(button.first);
      expect(selected, isNull);
      await tester.tap(button.last);
      expect(selected?.code, _school.code);
      expect(opened, 2);
    });

    testWidgets(
      '${role.label} selects an admin without a pop-up, uses a separate token and exits',
      (tester) async {
        _resize(tester, role == PlatformRole.accountManager ? 375 : 1250);
        final api = _Api(role);
        await _open(tester, api);
        expect(api.started, 0);
        await tester.tap(find.text('Demo School'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Change school'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Demo School'));
        await tester.pumpAndSettle();
        expect(find.text('Kojo Asare'), findsOneWidget);
        expect(find.textContaining('30-minute session'), findsOneWidget);
        expect(find.textContaining('Access is read-only'), findsOneWidget);
        expect(api.started, 0);
        await _start(tester);
        expect(api.started, 1);
        expect(find.text('Impersonating Ama Mensah'), findsOneWidget);
        expect(find.text('Initiated by Esi'), findsOneWidget);
        expect(find.text('School admin · Read-only'), findsOneWidget);
        expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
        expect(find.text('Workspace for SCH-DEMO'), findsOneWidget);
        expect(api.admin!.adminId, 15);
        expect(api.admin!.accessToken, 'delegated');
        expect(api.admin!.role, 'ADMINISTRATOR');
        await tester.tap(find.text('Open detail'));
        await tester.pumpAndSettle();
        expect(find.text('Admin detail'), findsOneWidget);
        expect(find.text('Impersonating Ama Mensah'), findsOneWidget);
        await tester.tap(find.text('End session'));
        await tester.pumpAndSettle();
        expect(api.ended, 1);
        expect(find.text('Platform'), findsOneWidget);
        expect(api.repository.accessToken, 'manager');
        expect(api.refreshes, 0);
      },
    );
  }

  testWidgets('an admin session expires on a phone and removes open dialogs', (
    tester,
  ) async {
    _resize(tester, 320);
    final api = _Api(PlatformRole.superAdmin)..duration = 3;
    await _open(tester, api, initial: true);
    await _start(tester);
    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    expect(find.text('Private details'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(api.ended, 1);
    expect(find.text('Private details'), findsNothing);
    expect(find.text('Platform'), findsOneWidget);
  });

  testWidgets(
    'a restricted action cannot refresh into platform access and revocation exits',
    (tester) async {
      final api = _Api(PlatformRole.accountManager);
      await _open(tester, api, initial: true);
      await _start(tester);
      await tester.tap(find.text('Check access'));
      await tester.pumpAndSettle();
      expect(api.checks, 1);
      expect(api.ended, 0);
      api.revoked = true;
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(api.checks, 2);
      expect(api.ended, 1);
      expect(api.refreshes, 0);
      expect(find.text('Platform'), findsOneWidget);
    },
  );

  testWidgets(
    'empty search, unavailable administrators and rejected starts never open the dashboard',
    (tester) async {
      final api = _Api(PlatformRole.accountManager)..empty = true;
      await _open(tester, api);
      await tester.enterText(find.byType(TextField), 'missing');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('No approved schools found.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Demo');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Demo School'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No active school administrators'),
        findsOneWidget,
      );
      api.empty = false;
      api.revoked = true;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      await _start(tester);
      expect(
        find.textContaining('Could not start the session'),
        findsOneWidget,
      );
      expect(api.admin, isNull);
      await tester.tap(find.text('Back to platform'));
      await tester.pumpAndSettle();
      expect(find.text('Platform'), findsOneWidget);
    },
  );

  testWidgets('leaving the route closes the session', (tester) async {
    final api = _Api(PlatformRole.superAccountManager);
    await _open(tester, api, initial: true);
    await _start(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(api.ended, 1);
  });
}

void _resize(WidgetTester tester, double width) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _start(WidgetTester tester) async {
  await tester.tap(find.text('Ama Mensah'));
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsNothing);
  expect(find.text('Start session'), findsNothing);
}

Future<void> _open(
  WidgetTester tester,
  _Api api, {
  bool initial = false,
}) async {
  var closed = false;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: StatefulBuilder(
        builder: (context, update) {
          if (closed) return const Scaffold(body: Text('Platform'));
          return SchoolAdminImpersonationScreen(
            managerName: 'Esi',
            repository: api.repository,
            initialSchool: initial
                ? (code: _school.code, name: _school.name)
                : null,
            onExit: () => update(() => closed = true),
            schoolBuilder: (session, checkAccess, endSession) {
              api.admin = session;
              return Builder(
                builder: (context) {
                  expect(SchoolAdminImpersonationScope.active(context), isTrue);
                  return Scaffold(
                    body: Column(
                      children: [
                        Text('Workspace for ${session.schoolId}'),
                        TextButton(
                          onPressed: () async =>
                              expect(await checkAccess(), isNull),
                          child: const Text('Check access'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const Scaffold(body: Text('Admin detail')),
                            ),
                          ),
                          child: const Text('Open detail'),
                        ),
                        TextButton(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => const AlertDialog(
                              content: Text('Private details'),
                            ),
                          ),
                          child: const Text('Open dialog'),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Api {
  _Api(this.role);
  final PlatformRole role;
  int started = 0, ended = 0, checks = 0, refreshes = 0, duration = 1800;
  bool empty = false, revoked = false;
  SchoolAdminSession? admin;
  late final repository = LivePlatformRepository(
    accessToken: 'manager',
    role: role,
    client: MockClient(send),
    onRefreshAccessToken: () async {
      refreshes++;
      return null;
    },
  );

  Future<http.Response> send(http.Request req) async {
    final path = req.url.path;
    if (path.endsWith('/admin-sessions/current')) {
      expect(req.headers['Authorization'], 'Bearer delegated');
      checks++;
      return http.Response('', revoked ? 401 : 204);
    }
    expect(req.headers['Authorization'], 'Bearer manager');
    if (path.endsWith('/admin-sessions/session-1/end')) {
      expect(req.method, 'POST');
      ended++;
      return http.Response('', 204);
    }
    if (path.endsWith('/schools/SCH-DEMO/admin-sessions')) {
      expect(req.method, 'POST');
      expect(jsonDecode(req.body), {'administratorId': 15});
      started++;
      if (revoked) return http.Response('', 403);
      return http.Response(
        jsonEncode({
          'id': 'session-1',
          'accessToken': 'delegated',
          'userId': 15,
          'firstName': 'Ama',
          'lastName': 'Mensah',
          'role': 'ADMINISTRATOR',
          'customSchoolId': _school.code,
          'schoolName': _school.name,
          'remainingSeconds': duration,
        }),
        200,
      );
    }
    if (path.endsWith('/schools/SCH-DEMO/administrators')) {
      return http.Response(
        jsonEncode([
          if (!empty) ...[
            {'id': 14, 'name': 'Kojo Asare', 'username': 'kojo'},
            {'id': 15, 'name': 'Ama Mensah', 'username': 'ama'},
          ],
        ]),
        200,
      );
    }
    final regular = role == PlatformRole.accountManager;
    expect(
      path,
      endsWith(
        regular
            ? '/api/account-managers/schools/paginated'
            : '/api/super-admin/dashboard/schools',
      ),
    );
    if (!regular) expect(req.url.queryParameters['status'], 'APPROVED');
    final laterPage = regular && req.url.queryParameters['page'] == '0';
    return http.Response(
      jsonEncode({
        'content': [
          {
            'schoolName': _school.name,
            'customSchoolId': _school.code,
            'registrationStatus': laterPage ? 'SUSPENDED' : 'APPROVED',
          },
        ],
        'totalPages': regular ? 2 : 1,
      }),
      200,
    );
  }
}

const _school = ManagedSchool(
  name: 'Demo School',
  code: 'SCH-DEMO',
  region: '',
  town: '',
  students: 0,
  staff: 0,
  status: SchoolStatus.approved,
  progress: 1,
  accountManager: '',
  subscriptionPlan: '',
  subscriptionStatus: '',
  renewalDate: '',
  lastActive: '',
  approvedDate: '',
  administratorName: '',
  administratorPhone: '',
  administratorEmail: '',
);
