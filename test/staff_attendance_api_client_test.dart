import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/staff_attendance/data/staff_attendance_api_client.dart';
import 'package:school_management_app/src/staff_attendance/domain/staff_attendance_models.dart';

void main() {
  test(
    'loads the dated staff register change history and legacy details',
    () async {
      final api = StaffAttendanceApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(
            request.url.path,
            endsWith(
              '/api/v2/staff-attendance/school/SCH-1/date/2026-12-18/history',
            ),
          );
          return http.Response(
            jsonEncode([
              {
                'action': 'CORRECTION',
                'changedBy': 'Ben Benasco',
                'changedAt': [2026, 12, 18, 10, 15, 0],
                'reason': 'Checked signed register',
                'recordCount': 1,
                'detailsRecorded': false,
                'changes': [
                  {
                    'personId': '1',
                    'personName': 'Ama Mensah',
                    'fields': [
                      {'field': 'Previous attendance', 'before': 'Present'},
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
        schoolId: 'SCH-1',
        date: DateTime(2026, 12, 18),
      );
      expect(history.single.changedAt, DateTime(2026, 12, 18, 10, 15));
      expect(history.single.changedBy, 'Ben Benasco');
      expect(history.single.reason, 'Checked signed register');
      expect(history.single.detailsRecorded, isFalse);
      expect(history.single.changes.single.fields.single.before, 'Present');
      expect(history.single.changes.single.fields.single.after, isNull);
    },
  );

  test(
    'staff attendance saves and loads manual minutes and legacy arrival times',
    () async {
      const staff = [
        StaffAttendancePerson(id: '1', name: 'Ama Mensah', role: 'Teacher'),
        StaffAttendancePerson(id: '2', name: 'Kofi Owusu', role: 'Bursar'),
        StaffAttendancePerson(id: '3', name: 'Joan Addo', role: 'Teacher'),
      ];
      var saved = false;
      final api = StaffAttendanceApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          if (request.method == 'PUT') {
            final rows = jsonDecode(request.body) as List;
            expect(
              request.url.path,
              endsWith('/api/v2/staff-attendance/daily-register'),
            );
            expect(rows.first['timeIn'], isNull);
            expect(rows.first['lateness'], {'late': true, 'minutesLate': 23});
            expect(rows[1]['timeIn'], '08:15');
            expect(rows[1].containsKey('lateness'), isFalse);
            expect(rows[2]['status'], 'PRESENT');
            expect(rows[2].containsKey('lateness'), isFalse);
            saved = true;
            return http.Response('[]', 200);
          }
          if (request.url.path.endsWith('/leave/availability')) {
            return http.Response('[]', 200);
          }
          expect(
            request.url.path,
            endsWith('/api/v2/staff-attendance/school/SCH/date/2026-12-18'),
          );
          return http.Response(
            jsonEncode([
              {
                'staffId': '1',
                'status': 'LATE',
                'lateness': {'late': true, 'minutesLate': 23},
              },
              {
                'staffId': '2',
                'status': 'LATE',
                'timeIn': '08:15',
                'lateness': {'late': true, 'minutesLate': 15},
              },
              {'staffId': '3', 'status': 'PRESENT'},
            ]),
            200,
          );
        }),
      );
      final entries = await api.saveDailyRegister(
        schoolId: 'SCH',
        termId: 9,
        date: DateTime(2026, 12, 18),
        entries: [
          StaffAttendanceEntry(
            person: staff[0],
            mark: StaffAttendanceMark.late,
            minutesLate: 23,
          ),
          StaffAttendanceEntry(
            person: staff[1],
            mark: StaffAttendanceMark.late,
            timeIn: '08:15',
            minutesLate: 15,
          ),
          StaffAttendanceEntry(
            person: staff[2],
            mark: StaffAttendanceMark.late,
            minutesLate: 30,
          ).copyWith(mark: StaffAttendanceMark.present),
        ],
        submit: true,
      );
      expect(saved, isTrue);
      expect(entries[0].minutesLate, 23);
      expect(entries[0].timeIn, isNull);
      expect(entries[1].minutesLate, 15);
      expect(entries[1].timeIn, '08:15');
      expect(entries[2].minutesLate, isNull);
    },
  );

  test(
    'a submitted correction sends its reason and only the changed staff',
    () async {
      const staff = [
        StaffAttendancePerson(id: '1', name: 'Ama Mensah', role: 'Teacher'),
        StaffAttendancePerson(id: '2', name: 'Kofi Owusu', role: 'Bursar'),
      ];
      var corrected = false;
      final api = StaffAttendanceApiClient(
        accessToken: 'test-token',
        client: MockClient((request) async {
          if (request.method == 'PUT') {
            final rows = jsonDecode(request.body) as List;
            expect(rows, hasLength(1));
            expect(rows.single['staffId'], '1');
            expect(rows.single['status'], 'LATE');
            expect(rows.single['registerStatus'], 'SUBMITTED');
            expect(rows.single['lateness'], {'late': true, 'minutesLate': 15});
            expect(
              rows.single['correctionReason'],
              'Checked the signed register',
            );
            corrected = true;
            return http.Response('[]', 200);
          }
          if (request.url.path.endsWith('/leave/availability')) {
            return http.Response('[]', 200);
          }
          return http.Response(
            jsonEncode([
              {
                'staffId': '1',
                'status': corrected ? 'LATE' : 'PRESENT',
                'registerStatus': corrected ? 'SUBMITTED' : 'DRAFT',
                'submittedAt': '2026-12-18T08:30:00',
                if (corrected) 'lateness': {'late': true, 'minutesLate': 15},
              },
              {
                'staffId': '2',
                'status': 'PRESENT',
                'registerStatus': 'SUBMITTED',
              },
            ]),
            200,
          );
        }),
      );
      final date = DateTime(2026, 12, 18);
      final original = await api.getDailyRegister(
        schoolId: 'SCH',
        date: date,
        people: staff,
      );
      expect(original.first.registerStatus, 'SUBMITTED');

      final saved = await api.saveDailyRegister(
        schoolId: 'SCH',
        termId: 9,
        date: date,
        entries: [
          original.first.copyWith(
            mark: StaffAttendanceMark.late,
            minutesLate: 15,
          ),
          original.last,
        ],
        submit: true,
        correctionReason: 'Checked the signed register',
        staffIdsToSave: {'1'},
      );
      expect(corrected, isTrue);
      expect(saved, hasLength(2));
      expect(saved.first.minutesLate, 15);
      expect(saved.last.mark, StaffAttendanceMark.present);
      expect(
        saved.every((entry) => entry.registerStatus == 'SUBMITTED'),
        isTrue,
      );
    },
  );
}
