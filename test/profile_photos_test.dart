import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/common/profile_photos.dart';
import 'package:school_management_app/src/common/photo_history.dart';

Widget portraits({
  bool canEdit = false,
  String? token = 'test',
  String school = 'school-a',
  int user = 1,
  Set<String> roles = const {'ADMINISTRATOR'},
  int count = 1,
}) => PhotoSession(
  school: school,
  token: token,
  user: user,
  roles: roles,
  editable: canEdit,
  child: MaterialApp(
    home: Scaffold(
      body: Wrap(
        children: [
          for (int index = 0; index < count; index++)
            ProfilePortrait(
              kind: 'STUDENT',
              id: 'P${index ~/ 2}',
              name: 'Sam',
              edit: true,
              child: const CircleAvatar(child: Text('S')),
            ),
        ],
      ),
    ),
  ),
);

void main() {
  testWidgets('Student photo uses the renewed token after the picker returns', (
    tester,
  ) async {
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
    final bytes = base64Decode(png);
    final picker = Completer<Object?>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('miguelruivo.flutter.plugins.filepicker'),
      (_) => picker.future,
    );
    final submissions = <http.Request>[];
    await http.runWithClient(
      () async {
        await tester.pumpWidget(portraits(canEdit: true));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.photo_camera_outlined));
        await tester.pumpAndSettle();
        expect(find.text('Reviewer'), findsNothing);
        expect(find.text('Reason'), findsNothing);
        await tester.tap(find.text('Choose photo'));
        await tester.pump();
        await tester.pumpWidget(portraits(canEdit: true, token: 'resumed'));
        picker.complete([
          {'name': 'portrait.png', 'size': bytes.length, 'bytes': bytes},
        ]);
        await tester.pumpAndSettle();
        // A scheduled token renewal can also occur while reviewing the image.
        await tester.pumpWidget(portraits(canEdit: true, token: 'renewed'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save photo'));
        await tester.pumpAndSettle();
        expect(find.text('This session has ended.'), findsNothing);
        expect(find.text('Photo saved.'), findsOneWidget);
        expect(submissions, hasLength(1));
        expect(submissions.single.headers['Authorization'], 'Bearer renewed');
        expect(submissions.single.headers['X-School-ID'], 'school-a');
        expect(jsonDecode(submissions.single.body), {
          'kind': 'STUDENT',
          'target': 'P0',
          'current': null,
          'removal': false,
          'image': png,
        });
      },
      () => MockClient((req) async {
        if (req.url.path.endsWith('/lookup')) return http.Response('{}', 200);
        if (req.method == 'GET') {
          return http.Response(
            '{"requiresApproval":false,"reviewers":[]}',
            200,
          );
        }
        submissions.add(req);
        return http.Response('{"id":28}', 200);
      }),
    );
  });

  testWidgets('Replacement changes to independent review only for removal', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(portraits(canEdit: true));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.photo_camera_outlined));
        await tester.pumpAndSettle();
        expect(find.text('Reason'), findsOneWidget);
        expect(find.text('Reviewer'), findsNothing);
        expect(find.text('Save photo'), findsOneWidget);
        await tester.tap(find.text('Remove photo'));
        await tester.pumpAndSettle();
        expect(find.text('Reviewer'), findsOneWidget);
        expect(find.text('Submit for approval'), findsOneWidget);
        expect(find.text('Save photo'), findsNothing);
      },
      () => MockClient(
        (req) async => http.Response(
          req.url.path.endsWith('/lookup')
              ? '{}'
              : '{"current":27,"requiresApproval":false,"reviewers":[{"id":2,"name":"School lead"}]}',
          200,
        ),
      ),
    );
  });

  testWidgets('Restoring a removed portrait requires a reviewer', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(portraits(canEdit: true));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.photo_camera_outlined));
        await tester.pumpAndSettle();
        expect(find.text('Reviewer'), findsOneWidget);
        expect(find.text('Reason'), findsOneWidget);
        expect(find.text('Submit for approval'), findsOneWidget);
        expect(find.text('Save photo'), findsNothing);
      },
      () => MockClient(
        (req) async => http.Response(
          req.url.path.endsWith('/lookup')
              ? '{}'
              : '{"current":null,"restoration":true,"requiresApproval":true,"reviewers":[{"id":2,"name":"School lead"}]}',
          200,
        ),
      ),
    );
  });

  test(
    'Photo log exports version references and escapes spreadsheet formulas',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final row = photoLogRow({
        'action': 'Replacement',
        'name': 'Ama Doe',
        'kind': 'STUDENT',
        'school': 'School',
        'target': 'STU-1',
        'reason': '=Example, "test"',
        'id': 4,
        'requestedBy': 'Alex',
        'createdAt': '2026-12-01T11:22:33',
        'previousPhoto': 3,
        'newPhoto': 4,
        'status': 'APPLIED',
      });
      expect(row['Status'], 'Saved directly');
      expect(photoLogCsv([row]), contains("'=Example"));
      expect(photoLogCsv([row]), contains('"#3","#4"'));
      final data = await photoLogPdf([row]);
      expect(ascii.decode(data.take(4).toList()), '%PDF');
    },
  );

  for (final change in {
    'sign-out': portraits(token: null),
    'another account': portraits(canEdit: true, user: 2),
    'another school': portraits(canEdit: true, school: 'school-b'),
    'a role change': portraits(canEdit: true, roles: {'HEAD_TEACHER'}),
    'removal of edit access': portraits(),
  }.entries) {
    testWidgets('Open editor cannot submit after ${change.key}', (
      tester,
    ) async {
      var submissions = 0;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(portraits(canEdit: true));
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.photo_camera_outlined));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Remove photo'));
          await tester.pumpAndSettle();
          await tester.pumpWidget(change.value);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Submit for approval'));
          await tester.pumpAndSettle();
          expect(submissions, 0);
          expect(find.text('This session has ended.'), findsOneWidget);
        },
        () => MockClient((req) async {
          if (req.url.path.endsWith('/lookup')) return http.Response('{}', 200);
          if (req.method == 'POST') submissions++;
          return http.Response(
            '{"current":27,"reviewers":[{"id":2,"name":"School lead"}]}',
            200,
          );
        }),
      );
    });
  }

  testWidgets(
    'Read-only lists batch unique photos by school and preserve initials on failure',
    (tester) async {
      final lookups = <http.Request>[];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(portraits(count: 76));
          await tester.pumpAndSettle();
          expect(lookups, hasLength(2));
          expect(lookups.map((r) => (jsonDecode(r.body) as List).length), [
            36,
            2,
          ]);
          expect(find.text('S'), findsNWidgets(76));
          expect(find.byIcon(Icons.photo_camera_outlined), findsNothing);
          await tester.pumpWidget(portraits(school: 'school-b'));
          await tester.pumpAndSettle();
          expect(lookups.last.headers['X-School-ID'], 'school-b');
          expect(lookups, hasLength(3));
          expect(find.text('S'), findsOneWidget);
          await tester.pumpWidget(portraits(canEdit: true, token: null));
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.photo_camera_outlined), findsNothing);
          expect(lookups, hasLength(3));
        },
        () => MockClient((req) async {
          lookups.add(req);
          return http.Response(
            '{}',
            req.headers['X-School-ID'] == 'school-a' ? 200 : 403,
          );
        }),
      );
    },
  );

  testWidgets('A pending portrait change blocks repeat submissions', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(portraits(canEdit: true));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.photo_camera_outlined));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('already awaiting approval'),
          findsOneWidget,
        );
        expect(find.text('Choose photo'), findsNothing);
        expect(find.text('Submit for approval'), findsNothing);
      },
      () => MockClient(
        (req) async => http.Response(
          req.url.path.endsWith('/lookup') ? '{}' : '{"pending":true}',
          200,
        ),
      ),
    );
  });

  testWidgets(
    'Removal asks an independent reviewer and sends the current portrait version',
    (tester) async {
      Map<String, dynamic>? request;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(portraits(canEdit: true));
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.photo_camera_outlined));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Remove photo'));
          await tester.pumpAndSettle();
          expect(
            find.text('Removal takes effect after approval.'),
            findsOneWidget,
          );
          expect(request, isNull);
          await tester.tap(find.text('Submit for approval'));
          await tester.pumpAndSettle();
          expect(request, {
            'kind': 'STUDENT',
            'target': 'P0',
            'reason': 'Remove outdated photo',
            'current': 27,
            'reviewer': 2,
            'removal': true,
          });
          expect(find.text('Photo change sent for approval.'), findsOneWidget);
        },
        () => MockClient((req) async {
          if (req.url.path.endsWith('/lookup')) return http.Response('{}', 200);
          if (req.method == 'GET') {
            return http.Response(
              '{"current":27,"pending":false,"requiresApproval":false,"reviewers":[{"id":2,"name":"School lead"}]}',
              200,
            );
          }
          request = jsonDecode(req.body);
          return http.Response('{"id":28}', 200);
        }),
      );
    },
  );
}
