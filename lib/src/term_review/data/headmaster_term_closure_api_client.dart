import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../admissions/data/admissions_api_client.dart';
import '../../classes/data/classes_api_client.dart';
import '../../config/api_config.dart';
import '../domain/headmaster_term_closure_models.dart';

class HeadmasterTermClosureApiClient implements NextTermPlacementRepository {
  HeadmasterTermClosureApiClient({
    required this.accessToken,
    this.onRefreshAccessToken,
    http.Client? client,
  }) : _client = client ?? http.Client();
  String? accessToken;
  final Future<String?> Function()? onRefreshAccessToken;
  final http.Client _client;

  @override
  Future<Map<String, dynamic>> practicePlacements(String schoolId) async {
    final classes = await ClassesApiClient(
      accessToken: accessToken,
      onRefreshAccessToken: onRefreshAccessToken,
      client: _client,
    ).getAllStreams(schoolId);
    final admissions = AdmissionsApiClient(
      accessToken: accessToken,
      onRefreshAccessToken: onRefreshAccessToken,
      client: _client,
    );
    final pupils = <AdmissionStudent>[];
    for (var page = 0; ; page++) {
      final batch = await admissions.getStudents(
        customSchoolId: schoolId,
        page: page,
      );
      pupils.addAll(batch.where((p) => p.status == 'ACTIVE'));
      if (batch.length < 300) break;
    }
    final result = <Map<String, dynamic>>[];
    for (final grade in classes) {
      final sections = grade.streams
          .where((section) => section.active)
          .toList();
      if (sections.isEmpty) continue;
      final students = <Map<String, dynamic>>[];
      for (final pupil in pupils.where((p) => p.gradeLevel == grade.name)) {
        final label = pupil.rawJson['section'];
        final section = sections.singleWhere(
          (s) => s.name == label || s.name == '${grade.name} - $label',
        );
        students.add({
          'id': pupil.customStudentId,
          'name': pupil.displayName,
          'currentClass': section.name,
          'sectionId': section.id,
        });
      }
      students.sort(
        (a, b) => (a['name'] as String).compareTo(b['name'] as String),
      );
      result.add({
        'name': grade.name,
        'sections': [
          for (final s in sections)
            {'id': s.id, 'name': s.name, 'capacity': s.capacity},
        ],
        'students': students,
      });
    }
    if (result.fold<int>(
          0,
          (total, g) => total + (g['students'] as List).length,
        ) !=
        pupils.length) {
      throw Exception(
        'Some pupils could not be matched to their current sections.',
      );
    }
    return {'classes': result, 'graduates': 0};
  }

  @override
  Future<HeadmasterTermClosure> get(String s) => _call('GET', s);
  Future<HeadmasterTermClosure> confirmNoFinanceActivity(
    String schoolId,
    int termId,
  ) => _call('POST', schoolId, action: 'terms/$termId/no-finance-activity');

  @override
  Future<HeadmasterTermClosure> saveDraft(
    String s,
    HeadmasterTermClosureInput i,
  ) => _call('PUT', s, action: 'draft', body: _body(i));
  @override
  Future<HeadmasterTermClosure> close(String s, HeadmasterTermClosureInput i) =>
      _call('POST', s, action: 'close', body: _body(i));
  @override
  Future<List<int>> downloadReport(String s) async {
    final u = Uri.parse(
      '${ApiConfig.baseUrl}/api/v2/headmaster-term-closures/school/$s/report',
    );
    var r = await _client.get(
      u,
      headers: {
        if (accessToken?.isNotEmpty == true)
          'Authorization': 'Bearer $accessToken',
      },
    );
    if ((r.statusCode == 401 || r.statusCode == 403) &&
        onRefreshAccessToken != null) {
      accessToken = await onRefreshAccessToken!();
      r = await _client.get(
        u,
        headers: {
          if (accessToken?.isNotEmpty == true)
            'Authorization': 'Bearer $accessToken',
        },
      );
    }
    if (r.statusCode < 200 || r.statusCode >= 300) throw Exception(_error(r));
    return r.bodyBytes;
  }

  Map<String, Object?> _body(HeadmasterTermClosureInput i) => {
    'actorUserId': i.actorUserId,
    'warningAcknowledgements': i.acknowledgements,
    'facilities': i.facilities,
    'confirmation': i.confirmation,
    if (i.termId != null) 'termId': i.termId,
    if (i.submitInspection) 'submitInspection': true,
  };
  @override
  Future<Map<String, dynamic>> placements(
    String schoolId,
    int closedTermId,
    int nextTermId,
  ) => _request(
    'GET',
    schoolId,
    action: 'terms/$closedTermId/placements',
    queryParameters: {'nextTermId': '$nextTermId'},
  );

  @override
  Future<Map<String, dynamic>> beginNextTerm(
    String schoolId,
    int closedTermId,
    int nextTermId, {
    Map<String, int>? sections,
  }) => _request(
    'POST',
    schoolId,
    body: sections,
    action: 'terms/$closedTermId/begin-next',
    queryParameters: {'nextTermId': '$nextTermId'},
  );

  Future<Map<String, dynamic>> _request(
    String method,
    String s, {
    String? action,
    Object? body,
    Map<String, String>? queryParameters,
  }) async {
    Future<http.Response> go() {
      final u = Uri.parse(
        '${ApiConfig.baseUrl}/api/v2/headmaster-term-closures/school/$s${action == null ? '' : '/$action'}',
      ).replace(queryParameters: queryParameters);
      final h = {
        'Content-Type': 'application/json',
        if (accessToken?.isNotEmpty == true)
          'Authorization': 'Bearer $accessToken',
      };
      return method == 'PUT'
          ? _client.put(u, headers: h, body: jsonEncode(body))
          : method == 'POST'
          ? _client.post(u, headers: h, body: jsonEncode(body))
          : _client.get(u, headers: h);
    }

    var r = await go();
    if ((r.statusCode == 401 || r.statusCode == 403) &&
        onRefreshAccessToken != null) {
      accessToken = await onRefreshAccessToken!();
      r = await go();
    }
    if (r.statusCode < 200 || r.statusCode >= 300) throw Exception(_error(r));
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }

  Future<HeadmasterTermClosure> _call(
    String method,
    String schoolId, {
    String? action,
    Object? body,
  }) async {
    final j = await _request(method, schoolId, action: action, body: body);
    int n(Object? x) => int.tryParse('$x') ?? 0;
    Map<String, dynamic> m(String k) =>
        j[k] is Map ? Map<String, dynamic>.from(j[k] as Map) : {};
    final transitionPreview = m('transitionPreview');
    await _addTermDates(
      schoolId: schoolId,
      currentTermId: n(j['termId']),
      preview: transitionPreview,
    );
    return HeadmasterTermClosure(
      termId: n(j['termId']),
      status: '${j['closureStatus']}',
      termClosed: j['termClosed'] == true,
      readyToClose: j['readyToClose'] == true,
      items: (j['items'] as List? ?? []).whereType<Map>().map((e) {
        final x = Map<String, dynamic>.from(e);
        return TermClosureItem(
          key: '${x['key']}',
          label: '${x['label']}',
          status: '${x['status']}',
          severity: '${x['severity']}',
          detail: '${x['detail']}',
          resolution: x['resolution']?.toString(),
          canConfirmNoFinanceActivity:
              x['canConfirmNoFinanceActivity'] != false,
        );
      }).toList(),
      acknowledgements: m(
        'warningAcknowledgements',
      ).map((k, v) => MapEntry(k, '$v')),
      facilities: m('facilities'),
      summary: m('summary'),
      transitionPreview: transitionPreview,
      transition: m('transition'),
    );
  }

  Future<void> _addTermDates({
    required String schoolId,
    required int currentTermId,
    required Map<String, dynamic> preview,
  }) async {
    if (preview['available'] != true) return;
    final nextTermId = int.tryParse('${preview['nextTermId']}');
    if (currentTermId <= 0 || nextTermId == null || nextTermId <= 0) return;
    try {
      final current = await _term(schoolId, currentTermId);
      final next = await _term(schoolId, nextTermId);
      preview['currentTermClosingDate'] =
          current['closingDate'] ?? current['endDate'];
      preview['operationalStartDate'] =
          next['operationalStartDate'] ?? next['startDate'];
      preview['teachingStartDate'] =
          next['teachingStartDate'] ?? next['startDate'];
      preview['teachingEndDate'] = next['teachingEndDate'] ?? next['endDate'];
      preview['closingDate'] = next['closingDate'] ?? next['endDate'];
    } catch (_) {
      // Keep the closure endpoint's partial preview if term-date hydration fails.
    }
  }

  Future<Map<String, dynamic>> _term(String schoolId, int termId) async {
    Future<http.Response> get() => _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/api/academic-terms/$termId?customSchoolId=${Uri.encodeQueryComponent(schoolId)}',
      ),
      headers: {
        'Accept': 'application/json',
        if (accessToken?.isNotEmpty == true)
          'Authorization': 'Bearer $accessToken',
      },
    );

    var response = await get();
    if ((response.statusCode == 401 || response.statusCode == 403) &&
        onRefreshAccessToken != null) {
      accessToken = await onRefreshAccessToken!();
      response = await get();
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_error(response));
    }
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  String _error(http.Response r) {
    try {
      final j = jsonDecode(r.body);
      return '${j['message'] ?? j['detail'] ?? j['error'] ?? r.body}';
    } catch (_) {
      return r.body;
    }
  }
}
