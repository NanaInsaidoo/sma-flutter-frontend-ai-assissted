import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/attendance/data/attendance_api_client.dart';

void main() {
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
