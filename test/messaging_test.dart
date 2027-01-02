import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/messaging/messages_view.dart';
import 'package:school_management_app/src/messaging/messaging_api.dart';

const direct = {
  'id': 'abc',
  'kind': 'DIRECT',
  'state': 'PUBLISHED',
  'title': 'School office',
  'unread': 1,
  'preview': 'Welcome',
  'at': 1752016262,
};
const notice = {
  'id': 'def',
  'kind': 'ANNOUNCEMENT',
  'state': 'PUBLISHED',
  'title': 'Library day',
  'unread': 0,
  'preview': 'Bring a library card.',
  'at': '2026-05-12T16:00:00Z',
};
const directory = {
  'people': [
    {
      'id': 9,
      'name': 'School office',
      'role': 'School leadership',
      'guardian': false,
    },
    {'id': 7, 'name': 'Class teacher', 'role': 'Teacher', 'guardian': false},
  ],
  'groups': false,
  'broadcast': false,
  'simulation': true,
  'channels': [],
  'preferenceChannels': ['PUSH', 'SMS', 'EMAIL', 'WHATSAPP'],
};

http.Response json(Object data, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(data)),
  code,
  headers: {'content-type': 'application/json'},
);

class Fixture {
  final requests = <http.Request>[];
  List<MessageJson> rooms = [direct, notice];
  MessageJson roster = directory;
  bool blocked = false;
  bool failSend = false;
  bool leader = false;
  final policy = <String, bool>{
    'familyChat': true,
    'staffGroups': true,
    'teacherAnnouncements': true,
    'reactions': true,
    'forwarding': true,
    'presence': true,
    'reviewAll': false,
  };
  bool sharing = false;
  String? reaction;
  MessageJson? activity;
  MessageJson? quote;
  bool forwarded = false;
  List<MessageJson> reports = [];
  List<MessageJson>? history;
  late final hub = MessageHub(
    MessagingApi(
      school: 'SCH-A',
      token: 'test-token',
      client: MockClient((request) async {
        requests.add(request);
        final route = request.url.path.split('/api/messages').last;
        if (blocked) return json({'message': 'sensitive internals'}, 403);
        if (route == '/directory') return json(roster);
        if (route == '/preferences') return json({});
        if (route == '/settings') {
          return json({
            'policy': policy,
            'sharing': sharing,
            'leader': leader,
            'pendingReports': reports.length,
          });
        }
        if (route == '/reports' || route == '/platform/reports') {
          return json(reports);
        }
        if (route == '/reports/5' || route == '/platform/reports/5') {
          return json({
            'report': reports.first,
            'body': reports.first['body'],
            'reason': reports.first['reason'],
            'sentAt': direct['at'],
            'history': [
              {'action': 'SUBMITTED', 'at': direct['at']},
            ],
          });
        }
        if (route.endsWith('/targets')) {
          return json({
            'people': [(directory['people'] as List).last],
            'groups': [],
          });
        }
        if (route == '/search') {
          return json({
            'hits': [
              {
                'post': 17,
                'room': 'abc',
                'author': 'Staff',
                'at': direct['at'],
                'preview': 'A message to read.',
              },
            ],
            'more': false,
          });
        }
        if (request.method == 'PUT') {
          final data = jsonDecode(request.body);
          if (route.endsWith('/reaction')) reaction = data['symbol'];
          if (route.endsWith('/activity')) sharing = data['enabled'];
          if (route.endsWith('/pin')) {
            rooms = [
              for (final r in rooms)
                if (route.startsWith('/${r['id']}/'))
                  {...r, 'pinned': data['enabled']}
                else
                  r,
            ];
          }
          return json({});
        }
        if (request.method == 'POST') {
          if (route.endsWith('/forward')) forwarded = true;
          if (route.endsWith('/decision')) {
            if (jsonDecode(request.body)['action'] == 'REVIEW') {
              reports.first['status'] = 'UNDER_REVIEW';
            } else {
              reports.clear();
            }
          }
          if (failSend && route.endsWith('/posts')) return json({}, 500);
          return json({'id': 'abc'});
        }
        if (route.isEmpty) return json(rooms);
        final room = rooms.firstWhere((r) => '/${r["id"]}' == route);
        final announcement = room['kind'] == 'ANNOUNCEMENT';
        return json({
          'room': room,
          'members': [],
          'canReply': !announcement && policy['familyChat'] == true,
          'reactionsAllowed': policy['reactions'],
          if (policy['familyChat'] == false)
            'restriction': 'Your school has paused family conversations.',
          if (activity != null) 'activity': activity,
          if (announcement && room['state'] == 'PUBLISHED') 'privateReplyTo': 9,
          if (announcement && room['canReview'] == true) ...{
            'audience': 'All parents',
            'delivery': {'SMS_OPTED_IN': 2},
            'scheduledFor': '2026-07-12T12:25:00Z',
          },
          'messages':
              history ??
              [
                {
                  'id': 17,
                  'author': 'Staff',
                  'at': room['at'],
                  'body': 'A message to read.',
                  'canForward': policy['forwarding'],
                  'forwarded': forwarded,
                  if (quote != null) 'quote': quote,
                  if (reaction != null) ...{
                    'myReaction': reaction,
                    'reactions': {reaction!: 1},
                  },
                },
              ],
        });
      }),
    ),
    live: false,
  );
  List<MessageJson> sent(String suffix) => [
    for (final req in requests)
      if (req.method != 'GET' &&
          req.url.path.endsWith(suffix) &&
          req.body.isNotEmpty)
        jsonDecode(req.body) as MessageJson,
  ];
  Future<void> show(
    WidgetTester tester, {
    double width = 1200,
    bool parent = false,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(hub.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessagesView(
            hub: hub,
            schoolName: 'School A',
            updates: parent ? const Text('Fee receipt') : null,
            unreadUpdates: parent,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'small screens show all filters and keep messages separate from fee updates',
    (tester) async {
      final f = Fixture();
      await f.show(tester, width: 320, parent: true);
      for (final option in [
        'All',
        'Unread',
        'Announcements',
        'Conversations',
        'Updates',
      ]) {
        expect(find.text(option).hitTestable(), findsOneWidget);
      }
      expect(find.text('School office'), findsOneWidget);
      await tap(tester, find.text('Unread'));
      expect(find.text('Library day'), findsNothing);
      await tap(tester, find.text('Updates'));
      expect(find.text('Fee receipt'), findsOneWidget);
      expect(find.text('School office'), findsNothing);
      await tap(tester, find.text('Announcements'));
      await tap(tester, find.text('Library day'));
      expect(find.text('Reply privately'), findsOneWidget);
      expect(find.byTooltip('Send message'), findsNothing);
      await tap(tester, find.text('Reply privately'));
      expect(find.text('School office'), findsOneWidget);
      expect(find.text('Staff group'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Announcement'),
        ),
        findsNothing,
      );
      await tester.enterText(
        find.byKey(const Key('message-body')),
        'Thanks for the reminder',
      );
      await tap(tester, find.text('Send'));
      final submitted = f.sent('/messages').single;
      expect(submitted['kind'], 'DIRECT');
      expect(submitted['recipients'], [9]);
      expect(submitted['message']['body'], 'Thanks for the reminder');
    },
  );

  testWidgets(
    'read markers, refresh, typing and retry preserve a draft and its send reference',
    (tester) async {
      final f = Fixture();
      await f.show(tester);
      await tap(tester, find.text('School office'));
      expect(f.sent('/read'), [
        {'through': 17},
      ]);
      f.hub.typing.add('other');
      await tester.pumpAndSettle();
      expect(find.text('Typing…'), findsNothing);
      f.hub.typing.add('abc');
      await tester.pumpAndSettle();
      expect(find.text('Typing…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Typing…'), findsNothing);
      f.failSend = true;
      await tester.enterText(find.byType(TextField).last, 'Thank you');
      await tap(tester, find.byTooltip('Send message'));
      expect(find.text('Thank you'), findsOneWidget);
      f.failSend = false;
      await tap(tester, find.byTooltip('Send message'));
      final sent = f.sent('/posts');
      expect(sent, hasLength(2));
      expect(sent.first['nonce'], sent.last['nonce']);
      expect(sent.first['body'], 'Thank you');
      expect(f.sent('/read'), hasLength(1));
      expect(
        f.requests.every(
          (r) =>
              r.headers['Authorization'] == 'Bearer test-token' &&
              r.headers['X-School-ID'] == 'SCH-A',
        ),
        isTrue,
      );
      f.blocked = true;
      await f.hub.refresh();
      await tester.pumpAndSettle();
      expect(find.text('A message to read.'), findsNothing);
      expect(find.textContaining('sensitive internals'), findsNothing);
      expect(f.hub.unread, 0);
    },
  );

  testWidgets(
    'reviewers see the audience, scheduled time, opted-in count and approval action',
    (tester) async {
      final f = Fixture();
      f.rooms = [
        // A reviewer can also be a member of the original audience.
        {...notice, 'canReview': true, 'state': 'REVIEW', 'unread': 1},
      ];
      await f.show(tester, width: 390);
      expect(f.hub.unread, 1);
      await tap(tester, find.text('Library day'));
      expect(find.text('All parents'), findsOneWidget);
      expect(find.textContaining('Scheduled for'), findsOneWidget);
      expect(find.text('SMS · 2 opted in'), findsOneWidget);
      expect(f.sent('/read'), isEmpty);
      expect(find.text('Reply privately'), findsNothing);
      await tap(tester, find.text('Approve'));
      expect(f.sent('/decision').single['action'], 'APPROVE');
    },
  );

  testWidgets(
    'local push opt-in does not initialize Firebase or prompt the operating system',
    (tester) async {
      final f = Fixture();
      await f.show(tester, width: 375);
      await tap(tester, find.byTooltip('Message preferences'));
      expect(find.textContaining('simulated'), findsOneWidget);
      await tap(tester, find.text('Push'));
      await tap(tester, find.text('Save'));
      expect(f.sent('/preferences').single, {
        'push': true,
        'email': false,
        'sms': false,
        'whatsapp': false,
        'deviceToken': 'simulated-device',
      });
    },
  );

  testWidgets(
    'the group composer hides parents and requires two staff members',
    (tester) async {
      final f = Fixture();
      f.roster = {
        ...directory,
        'groups': true,
        'people': [
          ...(directory['people'] as List),
          {'id': 18, 'name': 'Family name', 'role': 'Parent', 'guardian': true},
        ],
      };
      await f.show(tester, width: 375);
      await tap(tester, find.text('New message'));
      await tap(tester, find.text('Staff group'));
      expect(find.text('Family name'), findsNothing);
      await tap(tester, find.text('Class teacher'));
      await tap(tester, find.text('Send'));
      expect(find.text('Choose at least two staff members.'), findsOneWidget);
      expect(f.sent('/messages'), isEmpty);
    },
  );

  testWidgets(
    'pinning and reactions are reversible, quoted replies use the post ID',
    (tester) async {
      final f = Fixture();
      await f.show(tester, width: 355);
      await tap(tester, find.text('School office'));
      await tap(tester, find.byTooltip('Pin conversation'));
      expect(f.sent('/abc/pin').single, {'enabled': true});
      await tap(tester, find.byTooltip('Unpin conversation'));
      expect(f.sent('/abc/pin').last, {'enabled': false});
      await tap(tester, find.byTooltip('Message actions'));
      await tap(tester, find.byTooltip('Love'));
      expect(f.sent('/abc/posts/17/reaction').single, {'symbol': 'LOVE'});
      await tap(tester, find.byTooltip('Remove reaction'));
      expect(f.sent('/abc/posts/17/reaction').last, {'symbol': null});
      await tap(tester, find.byTooltip('Message actions'));
      await tap(tester, find.text('Reply'));
      expect(find.text('Replying to Staff'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('message-reply')),
        'School books',
      );
      await tap(tester, find.byTooltip('Send message'));
      expect(f.sent('/abc/posts').single['replyTo'], 17);
      expect(find.text('Replying to Staff'), findsNothing);
    },
  );

  testWidgets(
    'search opens older matches and quotes without reading newer messages',
    (tester) async {
      final f = Fixture();
      await f.show(tester);
      await tester.enterText(find.byType(TextField).first, 'Read');
      await tester.pumpAndSettle();
      expect(f.sent('/search').single['query'], 'read');
      await tap(tester, find.byKey(const ValueKey('match-17')));
      expect(
        f.requests.any((r) => r.url.queryParameters['before'] == '18'),
        isTrue,
      );
      expect(f.sent('/read'), isEmpty);
      f.quote = {'author': 'Staff', 'id': 3, 'preview': 'Original note'};
      await tap(tester, find.text('Back to latest'));
      expect(f.sent('/read').single['through'], 17);
      await tap(tester, find.text('Original note'));
      expect(
        f.requests.any((r) => r.url.queryParameters['before'] == '4'),
        isTrue,
      );
    },
  );

  testWidgets(
    'forwarding picks an eligible contact and never submits client text',
    (tester) async {
      final f = Fixture();
      await f.show(tester, width: 350);
      await tap(tester, find.text('School office'));
      await tap(tester, find.byTooltip('Message actions'));
      await tap(tester, find.text('Forward'));
      final searchField = find.byKey(const ValueKey('forward-search'));
      expect(tester.getSize(searchField).height, lessThan(90));
      await tester.enterText(
        find.descendant(of: searchField, matching: find.byType(TextField)),
        'Class',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 470);
      await tester.pumpAndSettle();
      expect(find.text('Class'), findsOneWidget);
      await tap(tester, find.text('Class teacher'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tap(tester, find.text('Forward'));
      final submission = f.sent('/abc/posts/17/forward').single;
      expect(submission.keys, unorderedEquals(['nonce', 'contact']));
      expect(submission['contact'], 7);
    },
  );

  testWidgets(
    'activity sharing is separate from alerts and live status is limited to direct messages',
    (tester) async {
      final f = Fixture();
      await f.show(tester, width: 385);
      expect(find.byTooltip('School messaging settings'), findsNothing);
      await tap(tester, find.byTooltip('Message preferences'));
      await tap(tester, find.text('Share online and last seen'));
      await tap(tester, find.text('Save'));
      expect(f.sent('/settings/activity').single, {'enabled': true});
      expect(f.sent('/preferences'), isEmpty);
      f.activity = {'online': true};
      await tap(tester, find.text('School office'));
      expect(find.text('Online'), findsOneWidget);
      f.activity = {'online': false, 'lastSeen': direct['at']};
      await tap(tester, find.byTooltip('Refresh conversation'));
      expect(find.textContaining('Last seen'), findsOneWidget);
    },
  );

  testWidgets(
    'school leaders can review single reports and change permissions on narrow screens',
    (tester) async {
      final f = Fixture()..leader = true;
      f.reports = [
        {
          'id': 5,
          'author': 'Sender',
          'status': 'OPEN',
          'category': 'BULLYING',
          'reason': 'Unwanted content',
          'body': 'Report example',
          'sentAt': direct['at'],
          'submittedAt': notice['at'],
        },
      ];
      await f.show(tester, width: 330);
      await tap(tester, find.byTooltip('Message reports'));
      await tap(tester, find.text('Bullying'));
      expect(find.text('Unwanted content'), findsOneWidget);
      await tap(tester, find.text('Start review'));
      await tap(tester, find.text('Remove message'));
      await tester.enterText(find.byType(TextField).last, 'Confirmed issue');
      await tester.pumpAndSettle();
      await tap(
        tester,
        find.widgetWithText(FilledButton, 'Remove message').last,
      );
      expect(f.sent('/reports/5/decision').last, {
        'action': 'REMOVE',
        'reason': 'Confirmed issue',
      });
      expect(find.text('No reports to review'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('School messaging settings'));
      await tap(tester, find.byKey(const ValueKey('policy-familyChat')));
      await tap(tester, find.text('Save permissions'));
      expect(f.sent('/settings/policy').single, {
        ...f.policy,
        'familyChat': false,
      });
    },
  );

  testWidgets(
    'announcements can be pinned and reported, paused chats stay readable',
    (tester) async {
      final f = Fixture();
      f.policy['familyChat'] = false;
      f.policy['reactions'] = false;
      f.policy['forwarding'] = false;
      await f.show(tester);
      await tap(tester, find.text('Library day'));
      await tap(tester, find.byTooltip('Pin announcement'));
      expect(f.sent('/def/pin').single, {'enabled': true});
      await tap(tester, find.byTooltip('Message actions'));
      expect(find.byTooltip('Like'), findsNothing);
      expect(find.text('Forward'), findsNothing);
      await tap(tester, find.text('Report message'));
      await tap(tester, find.byType(DropdownButtonFormField<String>));
      await tap(tester, find.text('Spam').last);
      await tester.enterText(find.byType(TextField).last, 'Please review');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Submit report'));
      expect(f.sent('/def/posts/17/report').single['reason'], 'Please review');
      expect(f.sent('/def/posts/17/report').single['category'], 'SPAM');
      await tap(tester, find.text('School office'));
      expect(find.textContaining('paused family'), findsOneWidget);
      expect(find.byKey(const Key('message-reply')), findsNothing);
    },
  );

  testWidgets('reporters see the outcome without review controls', (
    tester,
  ) async {
    final f = Fixture()
      ..reports = [
        {
          'id': 5,
          'category': 'THREAT',
          'status': 'REMOVED',
          'reason': 'My reason',
          'submittedAt': direct['at'],
          'body': 'Removed body',
        },
      ];
    await f.show(tester, width: 375);
    await tap(tester, find.byTooltip('My reports'));
    await tap(tester, find.text('Threat'));
    expect(find.text('My reason'), findsOneWidget);
    expect(find.text('Removed body'), findsNothing);
    expect(find.text('Remove message'), findsNothing);
    expect(find.text('Escalate report'), findsNothing);
    expect(
      f.requests
          .where((r) => r.url.path.endsWith('/reports'))
          .single
          .url
          .queryParameters['filter'],
      'MINE',
    );
  });

  testWidgets(
    'platform super admins can decide escalations with a bounded pause',
    (tester) async {
      final f = Fixture()
        ..reports = [
          {
            'id': 5,
            'author': 'Test staff',
            'category': 'HARASSMENT',
            'status': 'ESCALATED',
            'school': 'SCH-A',
            'reason': 'Help',
            'submittedAt': direct['at'],
            'body': 'Review this',
          },
        ];
      addTearDown(f.hub.dispose);
      await tester.pumpWidget(
        MaterialApp(home: MessageReportsScreen(api: f.hub.api, platform: true)),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Harassment'));
      expect(find.text('Escalate report'), findsNothing);
      await tap(tester, find.text('Remove message'));
      await tap(tester, find.byType(DropdownButtonFormField<String>));
      await tap(tester, find.text('24 hours').last);
      await tester.enterText(find.byType(TextField).last, 'After review');
      await tester.pumpAndSettle();
      await tap(
        tester,
        find.widgetWithText(FilledButton, 'Remove message').last,
      );
      expect(f.sent('/platform/reports/5/decision').single, {
        'action': 'REMOVE',
        'reason': 'After review',
        'pauseHours': 24,
      });
    },
  );

  testWidgets(
    'a tapped message opens nearby, flips at the bottom and dismisses without a modal sheet',
    (tester) async {
      final f = Fixture();
      f.history = List.generate(
        8,
        (i) => {
          'id': i + 1,
          'mine': i.isOdd,
          'author': 'Staff',
          'at': direct['at'],
          'body': 'Message $i',
          'canForward': true,
        },
      );
      await f.show(tester, width: 320);
      await tap(tester, find.text('School office'));
      final bottom = find.byKey(const ValueKey('message-actions-8'));
      final palette = find.byKey(const ValueKey('message-reactions'));
      await tap(tester, bottom);
      expect(find.byType(BottomSheet), findsNothing);
      final panel = find.byKey(const ValueKey('message-action-panel'));
      expect(
        tester.getBottomLeft(panel).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('message-reply'))).dy),
      );
      expect(find.text('Message 7'), findsOneWidget);
      expect(find.text('Report message'), findsNothing);
      expect(
        tester.getBottomLeft(find.text('Forward')).dy,
        lessThan(tester.getTopLeft(bottom).dy),
      );
      expect(tester.getTopLeft(palette).dx, greaterThanOrEqualTo(0));
      expect(tester.getTopRight(palette).dx, lessThanOrEqualTo(320));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
      final top = find.byKey(const ValueKey('message-actions-1'));
      await tap(tester, top);
      expect(
        tester.getTopLeft(palette).dy,
        greaterThan(tester.getBottomLeft(top).dy),
      );
      expect(find.text('Report message'), findsOneWidget);
      await tester.tapAt(const Offset(190, 50));
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
      expect(f.sent('/posts'), isEmpty);
    },
  );

  testWidgets(
    'long press on message text opens actions and incoming messages cannot retarget them',
    (tester) async {
      final f = Fixture();
      await f.show(tester, width: 370);
      await tap(tester, find.text('School office'));
      await tester.longPress(find.text('A message to read.'));
      await tester.pumpAndSettle();
      expect(find.text('Reply'), findsOneWidget);
      f.history = [
        {
          'id': 17,
          'author': 'Staff',
          'at': direct['at'],
          'body': 'A message to read.',
        },
        {
          'id': 18,
          'author': 'Staff',
          'at': direct['at'],
          'body': 'A new arrival',
        },
      ];
      await f.hub.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Reply'), findsNothing);
      await tap(tester, find.byKey(const ValueKey('message-actions-17')));
      await tap(tester, find.byTooltip('Like'));
      expect(f.sent('/abc/posts/17/reaction').single['symbol'], 'LIKE');
      expect(f.sent('/abc/posts/18/reaction'), isEmpty);
    },
  );

  testWidgets(
    'desktop hover reveals shortcuts for reactions and replies without shifting the message',
    (tester) async {
      final f = Fixture();
      await f.show(tester);
      await tap(tester, find.text('School office'));
      final text = find.text('A message to read.');
      final before = tester.getRect(text);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(before.center);
      await tester.pumpAndSettle();
      expect(tester.getRect(text), before);
      await tap(tester, find.byTooltip('React'));
      expect(find.byTooltip('Love'), findsOneWidget);
      expect(find.text('Forward'), findsNothing);
      await tap(tester, find.byTooltip('Love'));
      expect(f.sent('/abc/posts/17/reaction').single['symbol'], 'LOVE');
      await tap(tester, find.byTooltip('Reply to message'));
      expect(find.text('Replying to Staff'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      await tap(tester, find.byTooltip('Cancel reply'));
      await tap(tester, find.byTooltip('React'));
      expect(find.byTooltip('Thanks'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Thanks'), findsNothing);
      await tap(tester, find.byTooltip('Message actions'));
      expect(find.text('Forward'), findsOneWidget);
      expect(find.text('Report message'), findsOneWidget);
    },
  );

  testWidgets(
    'message text can still be selected and copied without the timestamp',
    (tester) async {
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final f = Fixture();
      await f.show(tester);
      await tap(tester, find.text('School office'));
      final area = tester.state<SelectionAreaState>(
        find
            .ancestor(
              of: find.text('A message to read.'),
              matching: find.byType(SelectionArea),
            )
            .first,
      );
      area.selectableRegion.selectAll(SelectionChangedCause.keyboard);
      await tester.pump();
      area.selectableRegion.contextMenuButtonItems
          .firstWhere((button) => button.type == ContextMenuButtonType.copy)
          .onPressed!();
      await tester.pumpAndSettle();
      expect(copied, 'A message to read.');
      expect(find.byKey(const ValueKey('message-action-panel')), findsNothing);
    },
  );

  test('a single token refresh preserves the selected school', () async {
    final attempts = <http.Request>[];
    final api = MessagingApi(
      school: 'SCH-A',
      token: 'expired',
      refreshToken: () async => 'renewed',
      client: MockClient((r) async {
        attempts.add(r);
        return attempts.length == 1 ? json({}, 401) : json([notice]);
      }),
    );
    addTearDown(api.close);
    expect((await api.rooms()).single.title, 'Library day');
    expect(attempts.map((r) => r.headers['X-School-ID']), ['SCH-A', 'SCH-A']);
    expect(attempts.last.headers['Authorization'], 'Bearer renewed');
  });
}
