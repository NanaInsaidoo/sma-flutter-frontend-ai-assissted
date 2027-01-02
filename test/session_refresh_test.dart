import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/app.dart';
import 'package:school_management_app/src/auth/data/auth_api_client.dart';
import 'package:school_management_app/src/auth/presentation/auth_screen.dart';
import 'package:school_management_app/src/platform/presentation/platform_admin_shell.dart';

const _session = {
  'role': 'ACCOUNT_MANAGER',
  'isAccountManager': true,
  'userId': 14,
  'accessToken': 'before',
  'refreshToken': 'test-only',
  'userName': 'test.manager',
};

Future<void> withApp(
  WidgetTester tester,
  Future<http.Response> Function() refresh,
  Future<void> Function() check,
) async {
  tester.view.physicalSize = const Size(1280, 840);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await http.runWithClient(
    () async {
      await tester.pumpWidget(const SchoolManagementApp());
      await tester.pumpAndSettle();
      final auth = tester.widget<AuthScreen>(find.byType(AuthScreen));
      auth.onAuthenticated(AuthSession.fromJson(_session));
      await tester.pumpAndSettle();
      expect(find.byType(PlatformAdminShell), findsOneWidget);
      await check();
      await tester.pumpWidget(const SizedBox.shrink());
    },
    () => MockClient((req) async {
      if (req.url.path.endsWith('/auth/refresh')) return refresh();
      return http.Response('{}', 200);
    }),
  );
}

void main() {
  const interval = Duration(minutes: 5);
  testWidgets(
    'a gateway outage retries without signing out or changing the token',
    (tester) async {
      int attempts = 0;
      await withApp(
        tester,
        () async {
          attempts++;
          if (attempts == 1) return http.Response('Bad Gateway', 502);
          if (attempts == 2) throw http.ClientException('offline');
          return http.Response(
            jsonEncode({'accessToken': 'after', 'role': 'ACCOUNT_MANAGER'}),
            200,
          );
        },
        () async {
          String? token() => tester
              .widget<PlatformAdminShell>(find.byType(PlatformAdminShell))
              .accessToken;
          await tester.pump(interval);
          expect(attempts, 1);
          expect(token(), 'before');
          await tester.pump(const Duration(seconds: 30));
          expect(attempts, 2);
          expect(token(), 'before');
          await tester.pump(const Duration(seconds: 30));
          await tester.pumpAndSettle();
          expect(attempts, 3);
          // The router keeps the current workspace mounted. A newly opened
          // screen must receive the recovered session.
          tester
              .widget<PlatformAdminShell>(find.byType(PlatformAdminShell))
              .onNavigatePath('/account-manager/schools');
          await tester.pumpAndSettle();
          expect(token(), 'after');
          await tester.pump(const Duration(seconds: 30));
          expect(attempts, 3);
          await tester.pump(interval);
          expect(attempts, 4);
        },
      );
    },
  );

  for (final status in [401, 403]) {
    testWidgets('refresh denied with $status immediately ends the session', (
      tester,
    ) async {
      int attempts = 0;
      await withApp(
        tester,
        () async {
          attempts++;
          return http.Response('{}', status);
        },
        () async {
          await tester.pump(interval);
          await tester.pumpAndSettle();
          expect(find.byType(AuthScreen), findsOneWidget);
          await tester.pump(interval);
          expect(attempts, 1);
        },
      );
    });
  }

  testWidgets(
    'a refresh completing after logout cannot restore the previous session',
    (tester) async {
      final pending = Completer<http.Response>();
      await withApp(tester, () => pending.future, () async {
        await tester.pump(interval);
        tester
            .widget<PlatformAdminShell>(find.byType(PlatformAdminShell))
            .onLogout();
        pending.complete(http.Response(jsonEncode(_session), 200));
        await tester.pumpAndSettle();
        expect(find.byType(AuthScreen), findsOneWidget);
        expect(find.byType(PlatformAdminShell), findsNothing);
      });
    },
  );
}
