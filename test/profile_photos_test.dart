import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/common/profile_photos.dart';

Widget portraits({
  bool canEdit = false,
  String? token = 'test',
  String school = 'school-a',
  int count = 1,
}) => PhotoSession(
  school: school,
  token: token,
  user: 1,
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
              '{"current":27,"pending":false,"reviewers":[{"id":2,"name":"School lead"}]}',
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
