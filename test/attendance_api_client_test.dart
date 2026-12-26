import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/attendance/data/attendance_api_client.dart';

void main() {
  test('loads correction history for the selected class and date', () async {
    final api = AttendanceApiClient(
      accessToken: 'test-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(
          request.url.path,
          endsWith('/api/schools/SCH-1/attendance/streams/22/change-history'),
        );
        expect(request.url.queryParameters['date'], '2026-12-18');
        return http.Response(
          jsonEncode([
            {
              'action': 'BULK_CORRECTION',
              'changedBy': 'Ama Mensah',
              'changedAt': '2026-12-18T13:47:05',
              'reason': 'Checked signed register',
              'recordCount': 1,
              'detailsRecorded': true,
              'changes': [
                {
                  'personId': 'STU-1',
                  'personName': 'Kofi Agyemang',
                  'fields': [
                    {
                      'field': 'Attendance',
                      'before': 'Present',
                      'after': 'Absent',
                    },
                  ],
                },
              ],
            },
          ]),
          200,
        );
      }),
    );

    final history = await api.getChangeHistory(
      customSchoolId: 'SCH-1',
      streamId: 22,
      date: DateTime(2026, 12, 18),
    );
    expect(history.single.changedAt, DateTime(2026, 12, 18, 13, 47, 5));
    expect(history.single.changedBy, 'Ama Mensah');
    expect(history.single.reason, 'Checked signed register');
    expect(history.single.changes.single.personName, 'Kofi Agyemang');
    expect(history.single.changes.single.fields.single.after, 'Absent');
  });

  test('term history reads the recorded-by name and timestamp', () async {
    final api = AttendanceApiClient(
      accessToken: 'test-token',
      client: MockClient(
        (request) async => http.Response(
          jsonEncode({
            'termId': 10,
            'teachingStartDate': '2026-12-16',
            'teachingEndDate': '2026-12-18',
            'days': [
              {
                'date': '2026-12-18',
                'status': 'NON_SCHOOL_DAY',
                'classOnlyNonSchoolDay': true,
                'eventName': 'Class non-school day',
                'eventDescription': 'Class excused',
                'recordedBy': 'Ama Mensah',
                'recordedAt': '2026-12-18T09:30:00',
              },
              {'date': '2026-12-17', 'status': 'NON_SCHOOL_DAY'},
            ],
          }),
          200,
        ),
      ),
    );
    final history = await api.getTermHistory(
      customSchoolId: 'SCH-1',
      gradeLevelId: 3,
      streamId: 22,
    );
    expect(history.days.first.recordedBy, 'Ama Mensah');
    expect(history.days.first.recordedAt, DateTime(2026, 12, 18, 9, 30));
    expect(history.days.last.recordedBy, isEmpty);
    expect(history.days.last.recordedAt, isNull);
  });

  test('register roster is requested for the attendance date', () async {
    final requests = <http.Request>[];
    final api = AttendanceApiClient(
      accessToken: 'test-token',
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('[]', 200);
      }),
    );
    await api.getRoster(
      customSchoolId: 'SCH-1',
      gradeLevelId: 9,
      streamId: 22,
      date: DateTime(2026, 12, 7),
    );
    expect(requests, hasLength(2));
    for (final request in requests) {
      expect(request.url.queryParameters['date'], '2026-12-07');
    }
  });

  test(
    'class-only and whole-school closures use their respective endpoints',
    () async {
      final requests = <http.Request>[];
      final api = AttendanceApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          requests.add(request);
          return http.Response('{}', 201);
        }),
      );
      final date = DateTime(2026, 12, 7);
      await api.markClassNonSchoolDay(
        customSchoolId: 'SCH-1',
        termId: 10,
        streamId: 22,
        date: date,
        name: 'Class activity',
        reason: 'Attendance officially excused',
      );
      await api.markNonSchoolDay(
        customSchoolId: 'SCH-1',
        termId: 10,
        date: date,
        name: 'School holiday',
        type: 'Holiday',
      );

      expect(
        requests.first.url.path,
        endsWith('/attendance/streams/22/non-school-day'),
      );
      expect(jsonDecode(requests.first.body), {
        'termId': 10,
        'date': '2026-12-07',
        'name': 'Class activity',
        'reason': 'Attendance officially excused',
      });
      expect(
        requests.last.url.path,
        endsWith('/staff-attendance/school/SCH-1/non-school-day'),
      );
      expect(jsonDecode(requests.last.body), {
        'termId': 10,
        'startDate': '2026-12-07',
        'endDate': '2026-12-07',
        'name': 'School holiday',
        'type': 'Holiday',
      });
    },
  );
}
