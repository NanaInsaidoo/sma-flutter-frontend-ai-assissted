import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/approvals/data/approval_api_client.dart';
import 'package:school_management_app/src/approvals/domain/approval_models.dart';
import 'package:school_management_app/src/notifications/data/school_notification_api_client.dart';
import 'package:school_management_app/src/notifications/presentation/school_notifications.dart';

Map<String, dynamic> _request(
  int id,
  String name, {
  String type = 'STUDENT_RECORD_CHANGE',
  String status = 'PENDING_APPROVAL',
}) => {
  'key': '$type:$id',
  'type': type,
  'entityId': id,
  'sourcePage': type == 'FINANCE_REQUISITION' ? 'expenses' : 'students',
  'status': status,
  'title': 'Record change · $name',
  'subtitle': 'Internal $id',
  'requesterName': 'Office',
  'stateToken': 'version-$id',
  'canApprove': status == 'PENDING_APPROVAL',
  'canReject': status == 'PENDING_APPROVAL',
  'reason': 'Protected reason $id',
  'detailSections': [
    {
      'title': 'Submitted changes',
      'entries': [
        {
          'title': 'Name',
          'fields': [
            {'label': 'Current', 'value': 'Before $id'},
            {'label': 'Proposed', 'value': 'After $id'},
          ],
        },
      ],
    },
  ],
};

Map<String, dynamic> _notice(
  int id,
  int change,
  String name, {
  String status = 'PENDING_APPROVAL',
}) => {
  'id': id,
  'type': 'STUDENT_RECORD_SUBMITTED',
  'title': 'Student record change',
  'sourceType': 'STUDENT_RECORD_EVENT',
  'sourceId': 999,
  'subject': name,
  'approvalKey': 'STUDENT_RECORD_CHANGE:$change',
  'status': status,
  'message': 'Private comments',
  'createdAt': [2026, 12, 30, 12, 10],
};

class _Bell {
  List<Map<String, dynamic>> notices = [_notice(70, 42, 'Kofi Example')];
  List<Map<String, dynamic>> approvals = [_request(42, 'Kofi Example')];
  List<Map<String, dynamic>> history = [];
  List<Map<String, dynamic>> pendingAccess = [];
  List<Map<String, dynamic>> ownRequests = [];
  int? openedAccess;
  final requests = <http.Request>[];
  Iterable<http.Request> get writes =>
      requests.where((r) => r.method == 'POST');
  bool failed = false, current = true;
  int? next;
  ApprovalItem? source;

  Future<http.Response> respond(http.Request request) async {
    requests.add(request);
    final url = request.url;
    http.Response json(Object data) => http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    if (url.path.endsWith('/notifications')) {
      if (failed) return http.Response('', 500);
      if (url.queryParameters['beforeId'] == '70') {
        return json({
          'notifications': [
            _notice(59, 24, 'Older request', status: 'APPROVED'),
          ],
        });
      }
      final unread = notices.where((n) => n['read'] != true).toList();
      return json({
        'unreadCount': unread.length,
        'pendingAccess': pendingAccess,
        'notifications': url.queryParameters['unread'] == 'true'
            ? unread
            : notices,
        'nextBeforeId': next,
      });
    }
    if (url.path.endsWith('/read-all')) {
      for (final n in notices) {
        n['read'] = true;
      }
      return json({});
    }
    if (url.path.endsWith('/read')) return json({'read': true});
    if (url.path.endsWith('/history')) return json({'items': history});
    if (url.path.endsWith('/approvals')) {
      return json({'myApprovals': approvals, 'myRequests': ownRequests});
    }
    if (url.path.endsWith('/actions')) return json({});
    throw StateError('Unexpected request $url');
  }

  Future<void> show(
    WidgetTester tester, {
    bool readOnly = false,
    double width = 1100,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = MockClient(respond);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openSchoolNotifications(
                context: context,
                schoolId: 'SCH',
                readOnly: readOnly,
                notifications: SchoolNotificationApiClient(
                  accessToken: 'local',
                  client: client,
                ),
                approvals: ApprovalApiClient(
                  accessToken: 'local',
                  client: client,
                ),
                onNotifications: (_) {},
                onInboxChanged: (_) {},
                onReload: () {},
                onOpenSource: (item) => source = item,
                onUpdate: (notice) async {
                  openedAccess = notice.sourceId;
                },
                isCurrent: () => current,
              ),
              child: const Text('Open bell'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open bell'));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'multiple leave events show one update per request, even for the same teacher',
    (tester) async {
      Map<String, dynamic> event(int id, int request) => {
        'id': id,
        'type': 'STAFF_LEAVE_SUBMIT',
        'title': 'Leave request approved',
        'sourceType': 'STAFF_LEAVE_EVENT',
        'sourceId': id + 20,
        'approvalKey': 'STAFF_LEAVE:$request',
        'subject': 'Test teacher',
        'status': 'APPROVED',
      };
      final bell = _Bell()
        ..approvals = []
        ..notices = [event(85, 6), event(84, 6), event(83, 5)];
      await bell.show(tester);
      expect(find.text('2 unread'), findsOneWidget);
      expect(find.text('View decision'), findsNWidgets(2));
      expect(find.text('Test teacher'), findsNWidgets(2));
    },
  );

  for (final type in ['GUARDIAN_RECORD_CHANGE', 'STAFF_RECORD_CHANGE']) {
    testWidgets(
      '$type opens the assigned change without exposing details in the bell',
      (tester) async {
        final bell = _Bell()
          ..notices = []
          ..approvals = [_request(33, 'Esi Example', type: type)];
        await bell.show(tester);
        expect(find.text('Esi Example'), findsOneWidget);
        expect(find.text('After 33'), findsNothing);
        await tester.tap(find.text('Review request'));
        await tester.pumpAndSettle();
        expect(find.text('After 33'), findsOneWidget);
        expect(find.text('Reject'), findsOneWidget);
        expect(bell.writes, isEmpty);
      },
    );
  }

  testWidgets(
    'older read access approvals stay in the queue under the unread filter',
    (tester) async {
      final bell = _Bell()
        ..approvals = []
        ..pendingAccess = [
          {
            'type': 'ACCESS_EXCEPTION_APPROVAL',
            'id': 5,
            'read': true,
            'sourceType': 'PERMISSION_EXCEPTION',
            'sourceId': 16,
            'status': 'PENDING',
            'title': 'Staff access request',
          },
        ];
      await bell.show(tester);
      await tester.tap(find.text('1 unread'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review request'));
      await tester.pumpAndSettle();
      expect(bell.openedAccess, 16);
      expect(bell.writes, isEmpty);
    },
  );

  testWidgets(
    'requester tasks include receipt confirmation and exclude approvals waiting on others',
    (tester) async {
      final bell = _Bell()
        ..approvals = []
        ..notices = []
        ..ownRequests = [
          _request(10, 'Pending'),
          _request(
            11,
            'Transfer',
            type: 'FINANCE_TOP_UP',
            status: 'AWAITING_RECIPIENT_CONFIRMATION',
          ),
        ];
      await bell.show(tester);
      expect(find.text('Top-up request'), findsOneWidget);
      expect(find.text('Review request'), findsNothing);
      expect(find.text('View request'), findsOneWidget);
      expect(find.text('Pending'), findsNothing);
    },
  );

  testWidgets(
    'opens the current request by key, never by notification or event ID',
    (tester) async {
      final bell = _Bell();
      await bell.show(tester);
      expect(find.text('Needs action'), findsOneWidget);
      expect(find.text('Kofi Example'), findsOneWidget);
      expect(find.textContaining('Protected reason'), findsNothing);
      expect(find.textContaining('Private comments'), findsNothing);
      expect(find.text('Approve'), findsNothing);
      expect(bell.writes, isEmpty);
      bell.approvals.insert(0, _request(999, 'Wrong person'));
      bell.approvals.last['stateToken'] = 'fresh';
      await tester.tap(find.text('Review request'));
      await tester.pumpAndSettle();
      expect(find.text('After 42'), findsOneWidget);
      expect(find.text('After 999'), findsNothing);
      expect(find.text('Approve'), findsOneWidget);
      expect(
        bell.writes.single.url.path,
        endsWith('/api/schools/SCH/notifications/70/read'),
      );
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(
        bell.writes.last.url.path,
        endsWith('/api/schools/SCH/approvals/STUDENT_RECORD_CHANGE/42/actions'),
      );
      expect(jsonDecode(bell.writes.last.body)['expectedStateToken'], 'fresh');
    },
  );

  testWidgets('phone mark all read keeps live work and sends no approval', (
    tester,
  ) async {
    final bell = _Bell();
    bell.notices.add(_notice(68, 42, 'Kofi Example'));
    await bell.show(tester, width: 320);
    expect(find.text('Review request'), findsOneWidget);
    expect(find.text('Updates'), findsNothing);
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    expect(bell.writes.single.url.path, endsWith('/notifications/read-all'));
    expect(bell.writes.single.url.queryParameters['throughId'], '70');
    expect(find.text('Mark all read'), findsNothing);
    expect(find.text('Review request'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('grouped decisions open the chosen historical detail', (
    tester,
  ) async {
    final bell = _Bell()
      ..approvals = []
      ..notices = [
        _notice(70, 42, 'Kofi Example', status: 'APPROVED'),
        _notice(69, 41, 'Ama Example', status: 'APPROVED'),
      ]
      ..history = [
        _request(42, 'Kofi Example', status: 'APPROVED'),
        _request(41, 'Ama Example', status: 'APPROVED'),
      ];
    await bell.show(tester);
    expect(find.textContaining('2 student changes approved'), findsOneWidget);
    await tester.tap(find.textContaining('Ama Example'));
    await tester.pumpAndSettle();
    expect(bell.writes.single.url.path, endsWith('/69/read'));
    expect(find.text('After 41'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
  });

  testWidgets('reassignment and school switches cannot act on stale work', (
    tester,
  ) async {
    final bell = _Bell();
    await bell.show(tester);
    bell.approvals = [];
    await tester.tap(find.text('Review request'));
    await tester.pumpAndSettle();
    expect(find.textContaining('no longer available'), findsOneWidget);
    expect(bell.writes, isEmpty);
    bell.approvals = [_request(42, 'Kofi Example')];
    await tester.tap(find.text('Open bell'));
    await tester.pumpAndSettle();
    bell.current = false;
    await tester.tap(find.text('Review request'));
    await tester.pumpAndSettle();
    expect(find.text('Approve'), findsNothing);
    expect(bell.writes, isEmpty);
  });

  testWidgets('impersonated school bell cannot mark read or act', (
    tester,
  ) async {
    final bell = _Bell();
    await bell.show(tester, readOnly: true, width: 360);
    expect(find.text('Read only'), findsOneWidget);
    expect(find.text('Mark all read'), findsNothing);
    await tester.tap(find.text('View summary'));
    await tester.pumpAndSettle();
    expect(find.text('Approve'), findsNothing);
    expect(bell.writes, isEmpty);
  });

  testWidgets(
    'failure retries, unread filter and cursor keep assigned requests',
    (tester) async {
      final bell = _Bell()
        ..failed = true
        ..next = 70;
      await bell.show(tester);
      expect(find.text('No notifications yet'), findsNothing);
      bell.failed = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 unread'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(bell.requests.last.url.queryParameters, {
        'beforeId': '70',
        'unread': 'true',
      });
      expect(find.text('Older request'), findsOneWidget);
      expect(find.text('Review request'), findsOneWidget);
    },
  );

  testWidgets(
    'requisitions without a persisted alert use their existing detail route',
    (tester) async {
      final bell = _Bell()
        ..notices = []
        ..approvals = [_request(57, 'Setup', type: 'FINANCE_REQUISITION')];
      await bell.show(tester);
      await tester.tap(find.text('Review request'));
      await tester.pumpAndSettle();
      expect(bell.source?.entityId, 57);
      expect(bell.writes, isEmpty);
    },
  );
}
