import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/common/public_id.dart';
import 'package:school_management_app/src/admissions/domain/guardian_directory.dart';
import 'package:school_management_app/src/incidents/data/incident_api_client.dart';
import 'package:school_management_app/src/incidents/domain/incident_models.dart';
import 'package:school_management_app/src/incidents/presentation/incidents_screen.dart';

void main() {
  testWidgets(
    'real incident view groups the reference while the model and API retain canonical IDs',
    (tester) async {
      final record = IncidentRecord(
        incidentId: 'INC8N4W6T2C9P',
        customSchoolId: 'SCH7K3M9R2X5A',
        incidentType: '1',
        incidentTypeName: 'Conduct',
        severity: 'MEDIUM',
        title: 'Review',
        description: 'A record',
        incidentDate: DateTime(2026, 11, 1),
        location: 'Classroom',
        status: 'CLOSED_RESOLVED',
      );
      Uri? requested;
      final api = IncidentApiClient(
        customSchoolId: record.customSchoolId,
        accessToken: 'token',
        client: MockClient((request) async {
          requested = request.url;
          return http.Response('%PDF-example', 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: IncidentDetailView(api: api, initial: record, onBack: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('INC-8N4W-6T-2C9P'), findsWidgets);
      expect(record.incidentId, 'INC8N4W6T2C9P');
      await api.downloadIncidentReport(record.incidentId);
      expect(requested!.path, contains('/INC8N4W6T2C9P/'));
      expect(requested!.toString(), isNot(contains('INC-8N4W')));
    },
  );

  test(
    'household public reference is searchable without replacing its operational numeric key',
    () {
      final entry = GuardianDirectoryEntry.fromJson({
        'customGuardianId': 'GUA6T2N8W4C7P',
        'householdId': 42,
        'householdPublicId': 'HHD9M3R5K7X2A',
        'firstName': 'Ama',
      });
      final household = GuardianDirectoryHousehold([entry], 1);
      expect(household.id, 42);
      expect(household.publicId, 'HHD9M3R5K7X2A');
      expect(household.matches('HHD-9M3R-5K-7X2A'), isTrue);
      expect(entry.matches('gua-6t2n-8w-4c7p'), isTrue);
    },
  );
  test('canonical IDs display with cosmetic grouping and round trip', () {
    expect(displayPublicId('STU8N4W6T2C9P'), 'STU-8N4W-6T-2C9P');
    expect(normalizePublicId(' stu-8n4w-6t-2c9p '), 'STU8N4W6T2C9P');
    expect(normalizePublicId('stu8n4w6t2c9p'), 'STU8N4W6T2C9P');
    expect(displayPublicId('STU-8N4W-6T-2C9P'), 'STU-8N4W-6T-2C9P');
  });

  test('legacy, external and malformed references remain exact', () {
    for (final value in [
      'STU-A1B2C3-0042',
      'EXP-ab12cd',
      'MOMO-123',
      '42',
      'STU-8N4W6T2C9P',
      'STU-8N4W--6T-2C9P',
      'STU8N4W6T2C9I',
      'XXX8N4W6T2C9P',
    ]) {
      expect(normalizePublicId(value), value);
      expect(displayPublicId(value), value);
    }
  });

  test('captions format IDs without changing longer values or URLs', () {
    expect(
      displayPublicIds('Student STU8N4W6T2C9P · School SCH7K3M9R2X5A'),
      'Student STU-8N4W-6T-2C9P · School SCH-7K3M-9R-2X5A',
    );
    expect(displayPublicIds('xSTU8N4W6T2C9P'), 'xSTU8N4W6T2C9P');
    expect(displayPublicIds('STU8N4W6T2C9P-extra'), 'STU8N4W6T2C9P-extra');
  });

  test(
    'search accepts canonical, grouped, lowercase and trailing characters',
    () {
      for (final query in [
        'STU-8N4W-6T-2C9P',
        'stu8n4w6t2c9p',
        'stu-8n4w',
        '2C9P',
      ]) {
        expect(publicIdMatches('STU8N4W6T2C9P', query), isTrue);
      }
      expect(publicIdMatches('STU-A1B2C3-0042', '0042'), isTrue);
      expect(publicIdMatches('STU-A1B2C3-0042', 'STUA1B2C30042'), isFalse);
    },
  );
}
