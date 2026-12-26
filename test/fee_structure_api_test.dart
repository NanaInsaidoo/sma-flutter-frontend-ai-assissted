import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/domain/fee_models.dart';

void main() {
  const responseBody = '''
  {
    "structureId": 91,
    "gradeLevelId": 12,
    "levelCode": "B6",
    "fullName": "Basic 6",
    "studentCount": 42,
    "version": 1,
    "status": "DRAFT",
    "totalPerTerm": 450,
    "feeItems": []
  }
  ''';

  FeeStructureItem item(
    String name,
    double amount, {
    String status = 'ACTIVE',
  }) => FeeStructureItem(
    feeId: 0,
    categoryId: 0,
    category: 'TUITION',
    feeName: name,
    amount: amount,
    description: '',
    status: status,
    dueDate: null,
    feeMasterItemId: name.toLowerCase().contains('tuition') ? 100 : 101,
  );

  test('loads structures from the versioned term-scoped route', () async {
    late http.Request captured;
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        captured = request;
        return http.Response('[$responseBody]', 200);
      }),
    );

    await api.getFeeStructuresForTerm(customSchoolId: 'SCH-001', termId: 44);

    expect(captured.method, 'GET');
    expect(captured.url.path, endsWith('/api/schools/SCH-001/fee-structures'));
    expect(captured.url.queryParameters['academicTermId'], '44');
  });

  test(
    'retains ISO approval timestamps and handles arrays without seconds',
    () {
      expect(
        FeeClassStructure.fromJson({
          'updatedAt': '2026-12-12T01:11:46.123456789',
        }).updatedAt,
        '2026-12-12T01:11:46.123456789',
      );
      expect(
        FeeClassStructure.fromJson({
          'updatedAt': [2026, 12, 12, 1, 11],
        }).updatedAt,
        '2026-12-12T01:11:00',
      );
    },
  );

  test('loads current and prepared academic terms for fee setup', () async {
    late http.Request captured;
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode([
            {
              'id': 44,
              'academicYear': {'name': '2026-2027'},
              'termType': {'name': 'First Term'},
              'lifecycleStatus': 'ACTIVE',
              'isCurrentTerm': true,
            },
            {
              'id': 45,
              'academicYear': {'name': '2026-2027'},
              'termType': {'name': 'Second Term'},
              'lifecycleStatus': 'PREPARED',
              'isCurrentTerm': false,
            },
          ]),
          200,
        );
      }),
    );

    final terms = await api.getAcademicTerms('SCH-001');

    expect(captured.url.path, endsWith('/api/academic-terms'));
    expect(captured.url.queryParameters['customSchoolId'], 'SCH-001');
    expect(terms.map((term) => term.id), [44, 45]);
    expect(terms.last.isPrepared, isTrue);
  });

  test('loads the controlled fee category list', () async {
    late http.Request captured;
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode([
            {'id': 1, 'name': 'Tuition'},
            {'id': 2, 'name': 'Feeding'},
          ]),
          200,
        );
      }),
    );

    final categories = await api.getFeeCategories();

    expect(captured.method, 'GET');
    expect(captured.url.path, endsWith('/fees/categories'));
    expect(categories.map((category) => category.name), ['Tuition', 'Feeding']);
  });

  test('distinguishes protected system items from custom catalogue items', () {
    final system = FeeMasterItem.fromJson({
      'id': 1,
      'code': 'TUITION',
      'itemName': 'Tuition Fee',
      'category': 'Tuition',
      'description': 'Academic tuition for the term',
      'active': true,
      'status': 'APPROVED',
      'hasApprovedVersion': true,
      'hasPendingChange': false,
      'systemDefined': true,
    });
    final custom = FeeMasterItem.fromJson({
      'id': 2,
      'code': 'SWIMMING',
      'itemName': 'Swimming Lessons',
      'category': 'Activities',
      'description': 'School swimming programme',
      'active': true,
      'status': 'APPROVED',
      'hasApprovedVersion': true,
      'hasPendingChange': false,
      'systemDefined': false,
    });

    expect(system.systemDefined, isTrue);
    expect(custom.systemDefined, isFalse);
  });

  test('saves a custom catalogue item without an approver', () async {
    late http.Request captured;
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 2,
            'code': 'SWIMMING',
            'itemName': 'Swimming Lessons',
            'category': 'Activities',
            'description': 'School swimming programme',
            'active': true,
            'status': 'APPROVED',
            'hasApprovedVersion': true,
            'hasPendingChange': false,
            'systemDefined': false,
          }),
          201,
        );
      }),
    );

    final saved = await api.saveFeeMasterItem(
      customSchoolId: 'SCH-001',
      itemId: 0,
      code: 'SWIMMING',
      itemName: 'Swimming Lessons',
      category: 'Activities',
      description: 'School swimming programme',
      active: true,
    );

    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    expect(captured.method, 'POST');
    expect(captured.url.path, endsWith('/fee-master'));
    expect(body.containsKey('approverId'), isFalse);
    expect(saved.status, 'APPROVED');
  });

  test('creates a draft with ordered fee items', () async {
    late http.Request captured;
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        captured = request;
        return http.Response(responseBody, 201);
      }),
    );

    await api.saveFeeStructure(
      customSchoolId: 'SCH-001',
      structureId: 0,
      gradeLevelId: 12,
      streamId: 33,
      termId: 44,
      feeItems: [item('Tuition fee', 400), item('ICT levy', 50)],
    );

    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    final items = body['feeItems'] as List<dynamic>;
    expect(captured.method, 'POST');
    expect(body['academicTermId'], 44);
    expect(body['gradeLevelId'], 12);
    expect(body['streamId'], 33);
    expect((items[0] as Map<String, dynamic>)['displayOrder'], 0);
    expect((items[1] as Map<String, dynamic>)['displayOrder'], 1);
  });

  test(
    'updates an existing structure without changing its class or term',
    () async {
      late http.Request captured;
      final api = FeeApiClient(
        accessToken: 'token',
        client: MockClient((request) async {
          captured = request;
          return http.Response(responseBody, 200);
        }),
      );

      await api.saveFeeStructure(
        customSchoolId: 'SCH-001',
        structureId: 91,
        gradeLevelId: 12,
        streamId: 33,
        termId: 44,
        feeItems: [
          item('Tuition fee', 450),
          item('ICT levy', 50, status: 'INACTIVE'),
        ],
      );

      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(captured.method, 'PUT');
      expect(captured.url.path, endsWith('/fee-structures/91'));
      expect(body.keys, ['feeItems']);
      final items = body['feeItems'] as List<dynamic>;
      expect((items.last as Map<String, dynamic>)['active'], false);
    },
  );

  test('withdraws, publishes and deletes through lifecycle routes', () async {
    final requests = <http.Request>[];
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        requests.add(request);
        return request.method == 'DELETE'
            ? http.Response('', 204)
            : http.Response(responseBody, 200);
      }),
    );

    await api.withdrawFeeStructure(customSchoolId: 'SCH-001', structureId: 90);
    await api.publishFeeStructure(customSchoolId: 'SCH-001', structureId: 91);
    await api.deleteFeeStructure(customSchoolId: 'SCH-001', structureId: 92);

    expect(requests[0].method, 'POST');
    expect(requests[0].url.path, endsWith('/fee-structures/90/withdraw'));
    expect(requests[1].method, 'POST');
    expect(requests[1].url.path, endsWith('/fee-structures/91/publish'));
    expect(requests[2].method, 'DELETE');
    expect(requests[2].url.path, endsWith('/fee-structures/92'));
  });
}
