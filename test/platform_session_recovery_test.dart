import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/platform/domain/platform_models.dart';
import 'package:school_management_app/src/platform/presentation/platform_admin_shell.dart';
import 'support/fake_platform_repository.dart';

void main() {
  testWidgets(
    'failed platform session offers a usable sign-in recovery action',
    (tester) async {
      tester.view.physicalSize = const Size(319, 808);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dashboard = Completer<AccountManagerSnapshot>();
      var signedOut = false;
      await tester.pumpWidget(
        MaterialApp(
          home: PlatformAdminShell(
            accessToken: 'expired-test-token',
            userDisplayName: 'Test administrator',
            role: PlatformRole.superAdmin,
            onRefreshAccessToken: () async => null,
            repository: FakePlatformRepository(),
            dashboardFuture: dashboard.future,
            cachedDashboard: null,
            onRefreshDashboard: () {},
            basePath: '/super-admin',
            initialPage: PlatformPage.overview,
            createSchool: false,
            resumeOnboarding: false,
            schoolCode: null,
            onNavigatePath: (_) {},
            onOpenSchoolAdministrator: ([school]) {},
            onLogout: () => signedOut = true,
          ),
        ),
      );
      dashboard.completeError(StateError('Test session expired'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Sign in again'), findsOneWidget);
      await tester.tap(find.text('Sign in again'));
      expect(signedOut, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
