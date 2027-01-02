import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../config/api_config.dart';

class AssessmentApiClient {
  AssessmentApiClient({
    required this.accessToken,
    this.onRefreshAccessToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  String? accessToken;
  final Future<String?> Function()? onRefreshAccessToken;
  final http.Client _client;

  Future<Map<String, dynamic>> getHandbookReference() async =>
      _map(_decodeBody(await _send('/api/grades/handbook')));

  Future<AssessmentGradingScale> getProjectGradingScale() async {
    final reference = await getHandbookReference();
    return AssessmentGradingScale(
      gradeLevelId: 0,
      gradeLevelName: 'Project feedback',
      items: _list(reference['projectBands'])
          .map(_map)
          .map(
            (item) => AssessmentGradingScaleItem(
              grade: _string(item['grade']),
              descriptor: _string(item['descriptor']),
              minPercentage: _double(item['minPercentage']) ?? 0,
              maxPercentage: _double(item['maxPercentage']) ?? 0,
              displayOrder: _int(item['displayOrder']) ?? 0,
            ),
          )
          .toList(),
    );
  }

  Future<List<Map<String, dynamic>>> getKgObservations({
    required String schoolId,
    required int streamId,
    required int subjectId,
    required int term,
    required int academicYearId,
  }) async {
    final query = Uri(
      queryParameters: {
        'streamId': '$streamId',
        'subjectId': '$subjectId',
        'term': '$term',
        'academicYearId': '$academicYearId',
      },
    ).query;
    return _list(
      _decodeBody(
        await _send(
          '/api/grades/schools/${Uri.encodeComponent(schoolId)}/kg-observations?$query',
        ),
      ),
    ).map(_map).toList();
  }

  Future<void> saveKgObservations({
    required String schoolId,
    required int streamId,
    required int subjectId,
    required int term,
    required int academicYearId,
    required List<Map<String, dynamic>> entries,
    String? vacationOverrideReason,
  }) async {
    await _send(
      '/api/grades/schools/${Uri.encodeComponent(schoolId)}/kg-observations',
      method: 'PUT',
      body: {
        'streamId': streamId,
        'subjectId': subjectId,
        'term': term,
        'academicYearId': academicYearId,
        'entries': entries,
        'vacationOverrideReason': vacationOverrideReason,
      },
    );
  }

  Future<Map<String, dynamic>> getKgMotorNote({
    required String schoolId,
    required int streamId,
    required String studentId,
    required int term,
    required int academicYearId,
  }) async {
    final query = Uri(
      queryParameters: {
        'streamId': '$streamId',
        'studentId': studentId,
        'term': '$term',
        'academicYearId': '$academicYearId',
      },
    ).query;
    final path =
        '/api/grades/schools/${Uri.encodeComponent(schoolId)}/kg-observations/motor-skills';
    return _map(_decodeBody(await _send('$path?$query')));
  }

  Future<void> saveKgMotorNote({
    required String schoolId,
    required int streamId,
    required String studentId,
    required int term,
    required int academicYearId,
    required String observation,
    String? vacationOverrideReason,
  }) async {
    await _send(
      '/api/grades/schools/${Uri.encodeComponent(schoolId)}/kg-observations/motor-skills',
      method: 'PUT',
      body: {
        'streamId': streamId,
        'studentId': studentId,
        'term': term,
        'academicYearId': academicYearId,
        'observation': observation,
        'vacationOverrideReason': vacationOverrideReason,
      },
    );
  }

  Future<AssessmentFormSetup> getFormSetup(String customSchoolId) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    final responses = await Future.wait([
      _send('/api/grade-levels/school/$schoolPath/all-streams'),
      _send('/api/schools/$schoolPath/subjects?active=true'),
      _send('/api/schools/$schoolPath/academic-context/current'),
      _send('/api/grade-levels/school/$schoolPath'),
    ]);

    final streamsBody = _decodeBody(responses[0]);
    final streamValues = streamsBody is Map<String, dynamic>
        ? _list(streamsBody['data'])
        : _list(streamsBody);
    final rawStreams = streamValues
        .map(_map)
        .where((item) => item['isActive'] != false)
        .map(
          (item) => AssessmentStreamOption(
            id: _int(item['id']) ?? 0,
            gradeLevelId: _int(item['gradeLevelId']) ?? 0,
            gradeName: _string(item['gradeLevelName']),
            streamName: _string(item['name']).isNotEmpty
                ? _string(item['name'])
                : _string(item['alias']),
            studentCount: _int(item['studentCount']) ?? 0,
          ),
        )
        .where((item) => item.id > 0 && item.label.isNotEmpty)
        .toList();

    final baseSubjects = _list(_decodeBody(responses[1]))
        .map(_map)
        .map(
          (item) => AssessmentSubjectOption(
            id: _int(item['id']) ?? 0,
            gradeLevelId: _int(item['gradeLevelId']) ?? 0,
            name: _string(item['subjectName']),
          ),
        )
        .where((item) => item.id > 0 && item.name.isNotEmpty)
        .toList();

    final context = _map(_decodeBody(responses[2]));
    final gradeLevelsBody = _decodeBody(responses[3]);
    final gradeLevelValues = gradeLevelsBody is Map<String, dynamic>
        ? _list(
            gradeLevelsBody['data'] ??
                gradeLevelsBody['gradeLevels'] ??
                gradeLevelsBody['content'] ??
                gradeLevelsBody['items'],
          )
        : _list(gradeLevelsBody);
    final gradeLevels = gradeLevelValues
        .map(_map)
        .map((item) {
          final nested = _map(item['gradeLevel']);
          final name = _string(
            item['gradeName'] ??
                item['gradeLevelName'] ??
                item['name'] ??
                nested['gradeName'] ??
                nested['gradeLevelName'] ??
                nested['name'],
          );
          return AssessmentGradeLevelOption(
            id: _int(item['gradeLevelId'] ?? item['id'] ?? nested['id']) ?? 0,
            name: name,
            finalGrade: item['finalGrade'] == true,
            isCustom: (item['isCustom'] ?? nested['isCustom']) == true,
            status: _string(item['status']),
            displayOrder:
                _int(item['displayOrder'] ?? nested['displayOrder']) ?? 0,
          );
        })
        .where(
          (item) =>
              item.id > 0 &&
              item.name.isNotEmpty &&
              item.status.toUpperCase() != 'INACTIVE',
        )
        .toList();

    // The all-streams endpoint currently returns the school-grade row id while
    // subjects and the grade-level endpoint use the canonical GES grade id.
    // Reconcile by the shared grade name so valid subjects are not filtered out.
    final canonicalGradeIds = <String, int>{
      for (final grade in gradeLevels)
        grade.name.trim().toLowerCase(): grade.id,
    };
    final streams = rawStreams
        .map(
          (stream) => AssessmentStreamOption(
            id: stream.id,
            gradeLevelId:
                canonicalGradeIds[stream.gradeName.trim().toLowerCase()] ??
                stream.gradeLevelId,
            gradeName: stream.gradeName,
            streamName: stream.streamName,
            studentCount: stream.studentCount,
          ),
        )
        .toList();
    final year = _map(context['academicYear']);
    final term = _map(context['academicTerm']);
    final termId = _int(term['id']) ?? 0;
    final termName = _string(term['name']);
    final availableStreamsBySubject = <int, Set<int>>{};
    if (termId > 0) {
      final availabilityResponses = await Future.wait(
        streams.map(
          (stream) => _send(
            '/api/schools/$schoolPath/streams/${stream.id}/term-subject-ids?academicTermId=$termId',
          ),
        ),
      );
      for (var index = 0; index < streams.length; index++) {
        final streamId = streams[index].id;
        for (final value in _list(_decodeBody(availabilityResponses[index]))) {
          final subjectId = _int(value);
          if (subjectId != null && subjectId > 0) {
            availableStreamsBySubject
                .putIfAbsent(subjectId, () => <int>{})
                .add(streamId);
          }
        }
      }
    }
    final subjects = baseSubjects
        .map(
          (subject) => AssessmentSubjectOption(
            id: subject.id,
            gradeLevelId: subject.gradeLevelId,
            name: subject.name,
            availableStreamIds:
                availableStreamsBySubject[subject.id] ?? const <int>{},
          ),
        )
        .toList();
    return AssessmentFormSetup(
      streams: streams,
      gradeLevels: gradeLevels,
      subjects: subjects,
      academicYearId: _int(year['id']) ?? 0,
      academicYearName: _string(year['name']),
      termId: termId,
      termName: termName,
      termSequence:
          _int(term['sequence']) ??
          _termSequenceFromName(termName) ??
          (termId >= 1 && termId <= 3 ? termId : 0),
      termClosed: term['closed'] == true,
      teachingStartDate: DateTime.tryParse(_string(term['teachingStartDate'])),
    );
  }

  Future<Map<String, dynamic>> createAssessment({
    required String customSchoolId,
    required Map<String, dynamic> body,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    return _map(
      _decodeBody(
        await _send(
          '/api/sba-new/schools/$schoolPath/assessments',
          method: 'POST',
          body: body,
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> updateAssessment({
    required String customSchoolId,
    required String assessmentId,
    required Map<String, dynamic> body,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    final assessmentPath = Uri.encodeComponent(assessmentId);
    return _map(
      _decodeBody(
        await _send(
          '/api/sba-new/schools/$schoolPath/assessments/$assessmentPath',
          method: 'PUT',
          body: body,
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> getAssessments({
    required String customSchoolId,
    required int streamId,
    required int term,
    required int academicYearId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    final assessments = <Map<String, dynamic>>[];
    var page = 0;
    int totalPages;
    do {
      final query = Uri(
        queryParameters: {
          'streamId': '$streamId',
          'term': '$term',
          'academicYearId': '$academicYearId',
          'page': '$page',
          'size': '100',
        },
      ).query;
      final decoded = _map(
        _decodeBody(
          await _send('/api/sba-new/schools/$schoolPath/assessments?$query'),
        ),
      );
      assessments.addAll(_list(decoded['assessments']).map(_map));
      totalPages = _int(decoded['totalPages']) ?? 1;
      page++;
    } while (page < totalPages);
    return assessments;
  }

  Future<Map<String, dynamic>> getAssessment({
    required String customSchoolId,
    required String assessmentId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    final assessmentPath = Uri.encodeComponent(assessmentId);
    return _map(
      _decodeBody(
        await _send(
          '/api/sba-new/schools/$schoolPath/assessments/$assessmentPath',
        ),
      ),
    );
  }

  Future<AssessmentGradingScale> getActiveGradingScale({
    required int gradeLevelId,
  }) async {
    final query = Uri(queryParameters: {'gradeLevelId': '$gradeLevelId'}).query;
    final decoded = _map(
      _decodeBody(await _send('/api/grading-scales/active?$query')),
    );
    final items =
        _list(decoded['items'])
            .map(_map)
            .map(
              (item) => AssessmentGradingScaleItem(
                grade: _string(item['grade']),
                descriptor: _string(item['descriptor']),
                minPercentage: _double(item['minPercentage']) ?? 0,
                maxPercentage: _double(item['maxPercentage']) ?? 100,
                displayOrder: _int(item['displayOrder']) ?? 0,
              ),
            )
            .where((item) => item.grade.isNotEmpty)
            .toList()
          ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    if (items.isEmpty) {
      throw const AssessmentApiException(
        'No grading scale is configured for this grade level.',
      );
    }
    return AssessmentGradingScale(
      gradeLevelId: _int(decoded['gradeLevelId']) ?? gradeLevelId,
      gradeLevelName: _string(decoded['gradeLevelName']),
      items: items,
    );
  }

  Future<void> deleteAssessment({
    required String customSchoolId,
    required String assessmentId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    final assessmentPath = Uri.encodeComponent(assessmentId);
    await _send(
      '/api/sba-new/schools/$schoolPath/assessments/$assessmentPath',
      method: 'DELETE',
    );
  }

  Future<AssessmentScoreSheetData> getScoreSheet({
    required String customSchoolId,
    required String assessmentId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    final assessmentPath = Uri.encodeComponent(assessmentId);
    final decoded = _map(
      _decodeBody(
        await _send(
          '/api/sba-new/schools/$schoolPath/assessments/$assessmentPath/scores',
        ),
      ),
    );
    final assessment = _map(decoded['assessment']);
    return AssessmentScoreSheetData(
      assessment: assessment,
      students: _list(decoded['scores'])
          .map(_map)
          .map(
            (item) => AssessmentStudentScore(
              studentId: _string(item['studentId']),
              firstName: _string(item['firstName']),
              lastName: _string(item['lastName']),
              score: _double(item['score']),
              maxScore: _double(item['maxScore']),
              percentage: _double(item['percentage']),
              status: _string(item['status']),
              remarks: _string(item['remarks']),
              reportGenerated: item['reportGenerated'] == true,
              reportPublished: item['reportPublished'] == true,
              correctionStatus: _string(item['correctionStatus']),
              proposedScore: _double(item['proposedScore']),
              makeUpId: _int(item['makeUpId']),
            ),
          )
          .where((item) => item.studentId.isNotEmpty)
          .toList(),
    );
  }

  String _makeUpPath(String school, String assessment) =>
      '/api/sba-new/schools/${Uri.encodeComponent(school)}/assessments/${Uri.encodeComponent(assessment)}/make-ups';

  Future<AssessmentMakeUp> createMakeUp({
    required String school,
    required String assessment,
    required DateTime date,
    required List<String> studentIds,
    String? paperName,
    List<int>? paper,
    String? vacationOverrideReason,
  }) async {
    final response = await _send(_makeUpPath(school, assessment), method: 'POST', body: {
      'date': date.toIso8601String().substring(0, 10),
      'studentIds': studentIds,
      if (paper != null) 'paper': base64Encode(paper),
      if (paperName != null) 'paperName': paperName,
      if (vacationOverrideReason != null) 'vacationOverrideReason': vacationOverrideReason,
    });
    return AssessmentMakeUp.fromJson(_map(_decodeBody(response)));
  }

  Future<void> saveMakeUpScores(String school, String assessment, int id,
      List<Map<String, dynamic>> scores) async {
    await _send('${_makeUpPath(school, assessment)}/$id/scores', method: 'PUT',
        body: {'assessmentId': assessment, 'scores': scores});
  }

  Future<void> cancelMakeUp(String school, String assessment, int id) async {
    await _send('${_makeUpPath(school, assessment)}/$id', method: 'DELETE');
  }

  Future<List<int>> getMakeUpPaper(String school, String assessment, int id) async {
    final response = await _send('${_makeUpPath(school, assessment)}/$id/paper');
    return response.bodyBytes;
  }

  Future<Map<String, dynamic>> saveScoreSheet({
    required String customSchoolId,
    required String assessmentId,
    required String submittedBy,
    required List<Map<String, dynamic>> scores,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    final assessmentPath = Uri.encodeComponent(assessmentId);
    return _map(
      _decodeBody(
        await _send(
          '/api/sba-new/schools/$schoolPath/assessments/$assessmentPath/scores',
          method: 'PUT',
          body: {
            'assessmentId': assessmentId,
            'submittedBy': submittedBy,
            'scores': scores,
          },
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> resetStudentScore({
    required String customSchoolId,
    required String assessmentId,
    required String studentId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    final assessmentPath = Uri.encodeComponent(assessmentId);
    final studentPath = Uri.encodeComponent(studentId);
    return _map(
      _decodeBody(
        await _send(
          '/api/sba-new/schools/$schoolPath/assessments/$assessmentPath/scores/$studentPath',
          method: 'DELETE',
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> requestReportScoreCorrection({
    required String customSchoolId,
    required String studentId,
    required String assessmentId,
    required double proposedScore,
    required String proposedRemarks,
    required String reason,
    String? assignedApprover,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    return _map(
      _decodeBody(
        await _send(
          '/api/report-corrections/schools/$schoolPath/score-requests',
          method: 'POST',
          body: {
            'customStudentId': studentId,
            'assessmentId': assessmentId,
            'proposedScore': proposedScore,
            'proposedRemarks': proposedRemarks,
            'reason': reason,
            if (assignedApprover != null && assignedApprover.trim().isNotEmpty)
              'assignedApprover': assignedApprover.trim(),
          },
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> requestReportSourceCorrection({
    required String customSchoolId,
    required String studentId,
    required int termId,
    required String correctionType,
    String proposedValue = '',
    Map<String, String> proposedRatings = const {},
    required String reason,
    required String assignedApprover,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    return _map(
      _decodeBody(
        await _send(
          '/api/report-corrections/schools/$schoolPath/source-requests',
          method: 'POST',
          body: {
            'customStudentId': studentId,
            'termId': termId,
            'correctionType': correctionType,
            'proposedValue': proposedValue,
            'proposedRatings': proposedRatings,
            'reason': reason,
            'assignedApprover': assignedApprover,
          },
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> getReportCorrectionApprovers({
    required String customSchoolId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    return _list(
      _decodeBody(
        await _send('/api/report-corrections/schools/$schoolPath/approvers'),
      ),
    ).map(_map).toList();
  }

  Future<List<Map<String, dynamic>>> getReportCorrections({
    required String customSchoolId,
    String? status,
    String? studentId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    final queryParameters = <String, String>{
      if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
      if (studentId != null && studentId.trim().isNotEmpty)
        'studentId': studentId.trim(),
    };
    final query = queryParameters.isEmpty
        ? ''
        : '?${Uri(queryParameters: queryParameters).query}';
    return _list(
      _decodeBody(
        await _send('/api/report-corrections/schools/$schoolPath$query'),
      ),
    ).map(_map).toList();
  }

  Future<Map<String, dynamic>> cancelReportCorrection({
    required String customSchoolId,
    required int requestId,
    required String reason,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    return _map(
      _decodeBody(
        await _send(
          '/api/report-corrections/schools/$schoolPath/$requestId/cancel',
          method: 'POST',
          body: {'note': reason.trim()},
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> decideReportCorrection({
    required String customSchoolId,
    required int requestId,
    required bool approve,
    required String note,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    return _map(
      _decodeBody(
        await _send(
          '/api/report-corrections/schools/$schoolPath/$requestId/${approve ? 'approve' : 'reject'}',
          method: 'POST',
          body: {'note': note},
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> regenerateReportCorrection({
    required String customSchoolId,
    required int requestId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    return _map(
      _decodeBody(
        await _send(
          '/api/report-corrections/schools/$schoolPath/$requestId/regenerate',
          method: 'POST',
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> publishReportCorrection({
    required String customSchoolId,
    required int requestId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    return _map(
      _decodeBody(
        await _send(
          '/api/report-corrections/schools/$schoolPath/$requestId/publish',
          method: 'POST',
        ),
      ),
    );
  }

  Future<List<CurriculumIndicatorData>> getCurriculumIndicators({
    required String grade,
    required String subject,
  }) async {
    final gradePath = Uri.encodeComponent(grade);
    final subjectPath = Uri.encodeComponent(subject);
    final response = await _send(
      '/api/sba-new/curriculum/$gradePath/$subjectPath',
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) return const [];

    final indicators = <CurriculumIndicatorData>[];
    for (final strandValue in _list(decoded['strands'])) {
      final strand = _map(strandValue);
      final strandName = _string(strand['name']);
      for (final substrandValue in _list(strand['substrands'])) {
        final substrand = _map(substrandValue);
        final substrandName = _string(substrand['name']);
        for (final indicatorValue in _list(substrand['indicators'])) {
          final indicator = _map(indicatorValue);
          final code = _string(indicator['code']);
          if (code.isEmpty) continue;
          indicators.add(
            CurriculumIndicatorData(
              id: _int(indicator['id']),
              code: code,
              description: _string(indicator['description']),
              strand: _string(indicator['strand']).isNotEmpty
                  ? _string(indicator['strand'])
                  : strandName,
              substrand: _string(indicator['substrand']).isNotEmpty
                  ? _string(indicator['substrand'])
                  : substrandName,
            ),
          );
        }
      }
    }
    return indicators;
  }

  Future<Map<String, dynamic>> getStreamReportReadiness({
    required String customSchoolId,
    required int streamId,
    required int term,
    required int academicYearId,
    int? academicTermId,
  }) async {
    final query = Uri(
      queryParameters: {
        'term': '$term',
        'academicYearId': '$academicYearId',
        if (academicTermId != null) 'academicTermId': '$academicTermId',
      },
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/grades/stream/$streamId/readiness?$query',
          extraHeaders: {'X-School-ID': customSchoolId},
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> getStreamGrades({
    required String customSchoolId,
    required int streamId,
    required int term,
    required int academicYearId,
  }) async {
    final query = Uri(
      queryParameters: {'term': '$term', 'academicYearId': '$academicYearId'},
    ).query;
    return _list(
      _decodeBody(
        await _send(
          '/api/grades/stream/$streamId/all-subjects?$query',
          extraHeaders: {'X-School-ID': customSchoolId},
        ),
      ),
    ).map(_map).toList();
  }

  Future<Map<String, dynamic>> generateStreamReports({
    required String customSchoolId,
    required int streamId,
    required int term,
    required int academicYearId,
    required String generatedBy,
    List<String> customStudentIds = const [],
    String? vacationOverrideReason,
  }) async {
    return _map(
      _decodeBody(
        await _send(
          '/api/grades/stream/generate-reports',
          method: 'POST',
          extraHeaders: {'X-School-ID': customSchoolId},
          body: {
            'streamId': streamId,
            'term': term,
            'academicYearId': academicYearId,
            // Final Report Management only creates a report after its full
            // readiness checklist is complete.
            'strictMode': true,
            'finalize': false,
            'generatedBy': generatedBy,
            if (customStudentIds.isNotEmpty)
              'customStudentIds': customStudentIds,
            if (vacationOverrideReason?.trim().isNotEmpty == true)
              'vacationOverrideReason': vacationOverrideReason!.trim(),
          },
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> getStudentReportCard({
    required String customSchoolId,
    required String customStudentId,
    required int termId,
    required int academicYearId,
  }) async {
    final studentPath = Uri.encodeComponent(customStudentId);
    final query = Uri(
      queryParameters: {
        'customSchoolId': customSchoolId,
        'termId': '$termId',
        'academicYearId': '$academicYearId',
      },
    ).query;
    return _map(
      _decodeBody(
        await _send('/api/report-cards/student/$studentPath/data?$query'),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> getStudentEvaluations({
    required String customStudentId,
    required int termId,
  }) async {
    final studentPath = Uri.encodeComponent(customStudentId);
    final query = Uri(queryParameters: {'termId': '$termId'}).query;
    return _list(
      _decodeBody(
        await _send('/api/student-evaluations/student/$studentPath?$query'),
      ),
    ).map(_map).toList();
  }

  Future<void> saveStudentEvaluations({
    required String customSchoolId,
    required String customStudentId,
    required int termId,
    required String evaluatedBy,
    required List<Map<String, dynamic>> evaluations,
  }) async {
    final existing = await getStudentEvaluations(
      customStudentId: customStudentId,
      termId: termId,
    );
    if (existing.isEmpty) {
      final query = Uri(queryParameters: {'evaluatedBy': evaluatedBy}).query;
      await _send(
        '/api/student-evaluations?$query',
        method: 'POST',
        body: {
          'customStudentId': customStudentId,
          'customSchoolId': customSchoolId,
          'termId': '$termId',
          'evaluations': evaluations,
        },
      );
      return;
    }

    final studentPath = Uri.encodeComponent(customStudentId);
    final query = Uri(
      queryParameters: {
        'customSchoolId': customSchoolId,
        'termId': '$termId',
        'evaluatedBy': evaluatedBy,
      },
    ).query;
    await _send(
      '/api/student-evaluations/$studentPath?$query',
      method: 'PUT',
      body: evaluations,
    );
  }

  Future<Map<String, dynamic>> publishStudentReportCard({
    required String customSchoolId,
    required String customStudentId,
    required int termId,
    required int term,
    required int academicYearId,
    required String publishedBy,
  }) async {
    final studentPath = Uri.encodeComponent(customStudentId);
    final query = Uri(
      queryParameters: {
        'customSchoolId': customSchoolId,
        'termId': '$termId',
        'term': '$term',
        'academicYearId': '$academicYearId',
        'publishedBy': publishedBy,
      },
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/report-cards/student/$studentPath/publish?$query',
          method: 'POST',
        ),
      ),
    );
  }

  Future<List<int>> getStudentReportCardPdf({
    required String customSchoolId,
    required String customStudentId,
    required int termId,
    required int academicYearId,
    bool download = false,
  }) async {
    final studentPath = Uri.encodeComponent(customStudentId);
    final query = Uri(
      queryParameters: {
        'customSchoolId': customSchoolId,
        'termId': '$termId',
        'academicYearId': '$academicYearId',
        'download': '$download',
      },
    ).query;
    final response = await _send(
      '/api/report-cards/student/$studentPath/pdf?$query',
      extraHeaders: const {'Accept': 'application/pdf'},
    );
    if (response.bodyBytes.isEmpty) {
      throw const AssessmentApiException(
        'The report PDF could not be generated.',
      );
    }
    return response.bodyBytes;
  }

  Future<ReportPrintPackageOptions> getReportPrintPackageOptions({
    required String customSchoolId,
    required int termId,
    required int academicYearId,
  }) async {
    final query = Uri(
      queryParameters: {
        'customSchoolId': customSchoolId,
        'termId': '$termId',
        'academicYearId': '$academicYearId',
      },
    ).query;
    return ReportPrintPackageOptions.fromJson(
      _map(
        _decodeBody(
          await _send('/api/report-cards/print-package/options?$query'),
        ),
      ),
    );
  }

  Future<List<int>> prepareReportPrintPackage({
    required String customSchoolId,
    required int termId,
    required int academicYearId,
    required String scope,
    required String organization,
    required bool includeHouseholdCoverSheet,
    List<int> gradeLevelIds = const [],
    List<int> streamIds = const [],
    List<String> customStudentIds = const [],
  }) async {
    final query = Uri(
      queryParameters: {'customSchoolId': customSchoolId},
    ).query;
    final response = await _send(
      '/api/report-cards/print-package/pdf?$query',
      method: 'POST',
      body: {
        'termId': termId,
        'academicYearId': academicYearId,
        'scope': scope,
        'organization': organization,
        'readyOnly': true,
        'includeHouseholdCoverSheet': includeHouseholdCoverSheet,
        'gradeLevelIds': gradeLevelIds,
        'streamIds': streamIds,
        'customStudentIds': customStudentIds,
      },
      extraHeaders: const {'Accept': 'application/pdf'},
      timeout: const Duration(minutes: 2),
    );
    if (response.bodyBytes.isEmpty) {
      throw const AssessmentApiException(
        'The school print package could not be prepared.',
      );
    }
    return response.bodyBytes;
  }

  Future<List<Map<String, dynamic>>> getReportCardRemarks({
    required String customSchoolId,
    required int termId,
  }) async {
    final schoolPath = Uri.encodeComponent(customSchoolId);
    return _list(
      _decodeBody(
        await _send('/api/report-card-remarks/school/$schoolPath/term/$termId'),
      ),
    ).map(_map).toList();
  }

  Future<Map<String, dynamic>> saveHeadTeacherComment({
    required String customSchoolId,
    required String studentId,
    required int termId,
    required String comment,
    required String expectedComment,
    required bool regenerate,
  }) async {
    final studentPath = Uri.encodeComponent(studentId);
    final query = Uri(
      queryParameters: {'customSchoolId': customSchoolId, 'termId': '$termId'},
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/report-card-remarks/student/$studentPath/head-teacher-comment?$query',
          method: 'PUT',
          body: {
            'comment': comment.trim(),
            'expectedComment': expectedComment,
            'regenerate': regenerate,
          },
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> saveReportProgression({
    required String customSchoolId,
    required String studentId,
    required int termId,
    required String decision,
  }) async {
    final studentPath = Uri.encodeComponent(studentId);
    final query = Uri(
      queryParameters: {'customSchoolId': customSchoolId, 'termId': '$termId'},
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/report-card-remarks/student/$studentPath/progression?$query',
          method: 'PUT',
          body: {'promotedTo': decision},
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> saveReportCardRemarks({
    required String submittedBy,
    required Map<String, dynamic> body,
  }) async {
    final query = Uri(queryParameters: {'submittedBy': submittedBy}).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/report-card-remarks?$query',
          method: 'POST',
          body: body,
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> reopenPublishedReport({
    required String customSchoolId,
    required String customStudentId,
    required int termId,
    required String reason,
  }) async {
    final studentPath = Uri.encodeComponent(customStudentId);
    final query = Uri(
      queryParameters: {'customSchoolId': customSchoolId, 'termId': '$termId'},
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/report-card-remarks/student/$studentPath/reopen?$query',
          method: 'POST',
          body: {'reason': reason.trim()},
        ),
      ),
    );
  }

  Future<http.Response> _send(
    String path, {
    String method = 'GET',
    Object? body,
    Map<String, String> extraHeaders = const {},
    bool retry = true,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (accessToken == null || accessToken!.isEmpty) {
      throw const AssessmentApiException('Please sign in again to continue.');
    }

    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}$path');
      final headers = {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
        ...extraHeaders,
      };
      final response =
          await (method == 'POST'
                  ? _client.post(uri, headers: headers, body: jsonEncode(body))
                  : method == 'PUT'
                  ? _client.put(uri, headers: headers, body: jsonEncode(body))
                  : method == 'DELETE'
                  ? _client.delete(uri, headers: headers)
                  : _client.get(uri, headers: headers))
              .timeout(timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      if ((response.statusCode == 401 || response.statusCode == 403) &&
          retry &&
          onRefreshAccessToken != null) {
        final refreshed = await onRefreshAccessToken!();
        if (refreshed != null && refreshed.isNotEmpty) {
          accessToken = refreshed;
          return _send(
            path,
            method: method,
            body: body,
            extraHeaders: extraHeaders,
            retry: false,
            timeout: timeout,
          );
        }
      }
      if (response.statusCode == 409 &&
          path.startsWith('/api/term-evaluations/')) {
        final data = _decodeBody(response);
        if (data is Map && data['changedStudentIds'] is List) {
          throw EvaluationChangedException(
            _message(response),
            (data['changedStudentIds'] as List)
                .map((id) => id.toString())
                .toSet(),
          );
        }
      }
      throw AssessmentApiException(
        _message(response),
        statusCode: response.statusCode,
      );
    } on TimeoutException {
      throw const AssessmentApiException(
        'The assessment request timed out. Please try again.',
      );
    } on AssessmentApiException {
      rethrow;
    } catch (_) {
      throw const AssessmentApiException(
        'Unable to complete the assessment request right now.',
      );
    }
  }

  Future<Map<String, dynamic>> releaseTermEvaluations({
    required String schoolId,
    required int termId,
    required String actor,
  }) async {
    final q = Uri(
      queryParameters: {
        'customSchoolId': schoolId,
        'termId': '$termId',
        'actor': actor,
      },
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/term-evaluations/release?$q',
          method: 'POST',
          body: const {},
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> syncTermEvaluations({
    required String schoolId,
    required int termId,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/term-evaluations/sync?$q',
          method: 'POST',
          body: const {},
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> lockTermEvaluations({
    required String schoolId,
    required int termId,
    required String actor,
  }) async {
    final q = Uri(
      queryParameters: {
        'customSchoolId': schoolId,
        'termId': '$termId',
        'actor': actor,
      },
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/term-evaluations/lock?$q',
          method: 'POST',
          body: const {},
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> getTermEvaluationDashboard({
    required String schoolId,
    required int termId,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    return _map(_decodeBody(await _send('/api/term-evaluations/dashboard?$q')));
  }

  Future<void> saveTermEvaluationAssignment({
    required int assignmentId,
    required String schoolId,
    required String staffId,
    required List<Map<String, dynamic>> students,
    Map<String, dynamic>? expectedRatings,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'staffId': staffId},
    ).query;
    await _send(
      '/api/term-evaluations/assignments/$assignmentId?$q',
      method: 'PUT',
      body: {
        if (expectedRatings != null) 'expectedRatings': expectedRatings,
        'students': students,
      },
    );
  }

  Future<Map<String, dynamic>> getTermEvaluationAssignment({
    required int assignmentId,
    required String schoolId,
  }) async {
    final q = Uri(queryParameters: {'customSchoolId': schoolId}).query;
    return _map(
      _decodeBody(
        await _send('/api/term-evaluations/assignments/$assignmentId?$q'),
      ),
    );
  }

  Future<void> submitTermEvaluationAssignment({
    required int assignmentId,
    required String schoolId,
    required String staffId,
    Map<String, dynamic>? expectedRatings,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'staffId': staffId},
    ).query;
    await _send(
      '/api/term-evaluations/assignments/$assignmentId/submit?$q',
      method: 'POST',
      body: {if (expectedRatings != null) 'expectedRatings': expectedRatings},
    );
  }

  Future<void> clearTermEvaluationAssignment({
    required int assignmentId,
    required String schoolId,
    Map<String, dynamic>? expectedRatings,
  }) async {
    final q = Uri(queryParameters: {'customSchoolId': schoolId}).query;
    await _send(
      '/api/term-evaluations/assignments/$assignmentId/responses?$q',
      method: 'DELETE',
      body: {if (expectedRatings != null) 'expectedRatings': expectedRatings},
    );
  }

  Future<void> reopenTermEvaluationAssignment({
    required int assignmentId,
    required String schoolId,
    required String actor,
    required String reason,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'actor': actor},
    ).query;
    await _send(
      '/api/term-evaluations/assignments/$assignmentId/reopen?$q',
      method: 'POST',
      body: {'reason': reason},
    );
  }

  Future<Map<String, String>> getConsolidatedEvaluation({
    required String studentId,
    required String schoolId,
    required int termId,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    final body = _map(
      _decodeBody(
        await _send(
          '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/consolidated?$q',
        ),
      ),
    );
    return body.map((key, value) => MapEntry(key, value.toString()));
  }

  Future<Map<String, dynamic>> getTermEvaluationReview({
    required String studentId,
    required String schoolId,
    required int termId,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/review?$q',
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> suggestTermEvaluationComment({
    required String studentId,
    required String schoolId,
    required int termId,
    required Map<String, String> finalRatings,
    int variant = 0,
  }) async {
    final q = Uri(
      queryParameters: {
        'customSchoolId': schoolId,
        'termId': '$termId',
        'variant': '$variant',
      },
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/comment-suggestion?$q',
          method: 'POST',
          body: {'finalRatings': finalRatings},
        ),
      ),
    );
  }

  Future<void> finalizeTermEvaluationReview({
    required String studentId,
    required String schoolId,
    required int termId,
    required String staffId,
    required Map<String, String> finalRatings,
    String? comment,
  }) async {
    final q = Uri(
      queryParameters: {
        'customSchoolId': schoolId,
        'termId': '$termId',
        'staffId': staffId,
      },
    ).query;
    await _send(
      '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/finalize?$q',
      method: 'POST',
      body: {'finalRatings': finalRatings, 'comment': comment},
    );
  }

  Future<void> saveTermEvaluationComment({
    required String studentId,
    required String schoolId,
    required int termId,
    required String comment,
    Map<String, dynamic>? expectedReviews,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    await _send(
      '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/comment?$q',
      method: 'PUT',
      body: {
        if (expectedReviews != null) 'expectedReviews': expectedReviews,
        'comment': comment.trim(),
      },
    );
  }

  Future<Map<String, dynamic>> submitTermEvaluationClassComments({
    required int assignmentId,
    required String schoolId,
    Map<String, dynamic>? expectedReviews,
    Map? commentVersions,
  }) async {
    final q = Uri(queryParameters: {'customSchoolId': schoolId}).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/term-evaluations/assignments/$assignmentId/submit-comments?$q',
          method: 'POST',
          body: {
            if (expectedReviews != null) 'expectedReviews': expectedReviews,
            if (commentVersions != null) 'commentVersions': commentVersions,
          },
        ),
      ),
    );
  }

  Future<void> startTermEvaluationLeadershipReview({
    required String studentId,
    required String schoolId,
    required int termId,
    Map<String, dynamic>? expectedReviews,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    await _send(
      '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/leadership-review/start?$q',
      method: 'POST',
      body: {if (expectedReviews != null) 'expectedReviews': expectedReviews},
    );
  }

  Future<void> approveTermEvaluationLeadershipReview({
    required String studentId,
    required String schoolId,
    required int termId,
    String? note,
    Map<String, dynamic>? expectedReviews,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    await _send(
      '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/leadership-review/approve?$q',
      method: 'POST',
      body: {
        if (expectedReviews != null) 'expectedReviews': expectedReviews,
        'note': note,
      },
    );
  }

  Future<void> undoTermEvaluationLeadershipApproval({
    required String studentId,
    required String schoolId,
    required int termId,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    await _send(
      '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/leadership-review/undo-approval?$q',
      method: 'POST',
      body: const {},
    );
  }

  Future<Map<String, dynamic>> approveTermEvaluationLeadershipReviews({
    required String schoolId,
    required int termId,
    required List<String> studentIds,
    Map<String, dynamic>? expectedReviews,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    return _map(
      _decodeBody(
        await _send(
          '/api/term-evaluations/leadership-review/approve-batch?$q',
          method: 'POST',
          body: {
            if (expectedReviews != null) 'expectedReviews': expectedReviews,
            'studentIds': studentIds,
          },
        ),
      ),
    );
  }

  Future<void> requestTermEvaluationChanges({
    required String studentId,
    required String schoolId,
    required int termId,
    required String reason,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    await _send(
      '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/leadership-review/request-changes?$q',
      method: 'POST',
      body: {'reason': reason.trim()},
    );
  }

  Future<void> adjustFinalTermEvaluationWordings({
    required String studentId,
    required String schoolId,
    required int termId,
    required Map<String, String> finalRatings,
    required String reason,
  }) async {
    final q = Uri(
      queryParameters: {'customSchoolId': schoolId, 'termId': '$termId'},
    ).query;
    await _send(
      '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/final-wordings?$q',
      method: 'POST',
      body: {'finalRatings': finalRatings, 'reason': reason},
    );
  }

  Future<void> requestEvaluationOverride({
    required String studentId,
    required String schoolId,
    required int termId,
    required String actor,
    required String criterion,
    required String proposedRating,
    required String reason,
  }) async {
    final q = Uri(
      queryParameters: {
        'customSchoolId': schoolId,
        'termId': '$termId',
        'actor': actor,
      },
    ).query;
    await _send(
      '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/overrides?$q',
      method: 'POST',
      body: {
        'criterion': criterion,
        'proposedRating': proposedRating,
        'reason': reason,
      },
    );
  }

  Future<void> decideEvaluationOverride({
    required int overrideId,
    required bool approve,
    required String actor,
    required String reason,
  }) async {
    final q = Uri(
      queryParameters: {'approve': '$approve', 'actor': actor},
    ).query;
    await _send(
      '/api/term-evaluations/overrides/$overrideId/decision?$q',
      method: 'POST',
      body: {'reason': reason},
    );
  }

  Future<void> acceptConsolidatedEvaluation({
    required String studentId,
    required String schoolId,
    required int termId,
    required String actor,
    String? comment,
  }) async {
    final q = Uri(
      queryParameters: {
        'customSchoolId': schoolId,
        'termId': '$termId',
        'actor': actor,
      },
    ).query;
    await _send(
      '/api/term-evaluations/students/${Uri.encodeComponent(studentId)}/accept?$q',
      method: 'POST',
      body: {'comment': comment},
    );
  }

  Future<void> remindTermEvaluationTeacher({
    required int assignmentId,
    required String schoolId,
    required int termId,
    required String actor,
    String? message,
  }) async {
    final q = Uri(
      queryParameters: {
        'customSchoolId': schoolId,
        'termId': '$termId',
        'actor': actor,
      },
    ).query;
    await _send(
      '/api/term-evaluations/assignments/$assignmentId/remind?$q',
      method: 'POST',
      body: {'message': message},
    );
  }

  dynamic _decodeBody(http.Response response) {
    if (response.body.trim().isEmpty) return const <String, dynamic>{};
    return jsonDecode(response.body);
  }

  String _message(http.Response response) {
    try {
      final body = jsonDecode(response.body);
      if (body is String && body.trim().isNotEmpty) return body.trim();
      if (body is List &&
          body.isNotEmpty &&
          body.first is String &&
          (body.first as String).trim().isNotEmpty) {
        return (body.first as String).trim();
      }
      if (body is Map<String, dynamic>) {
        final message = body['message'] ?? body['error'] ?? body['detail'];
        if (message is String && message.trim().isNotEmpty) return message;
      }
    } catch (_) {
      final raw = response.body.trim();
      if (raw.isNotEmpty) return raw;
    }
    return response.statusCode == 404
        ? 'The requested assessment resource was not found.'
        : 'Unable to complete the assessment request.';
  }

  static List<dynamic> _list(dynamic value) => value is List ? value : const [];
  static Map<String, dynamic> _map(dynamic value) =>
      value is Map<String, dynamic> ? value : const {};
  static String _string(dynamic value) => value?.toString().trim() ?? '';
  static int? _int(dynamic value) =>
      value is int ? value : int.tryParse(value?.toString() ?? '');
  static double? _double(dynamic value) => value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '');
  static int? _termSequenceFromName(String value) {
    final normalized = value.toLowerCase();
    if (normalized.contains('first') || normalized.contains('term 1')) return 1;
    if (normalized.contains('second') || normalized.contains('term 2')) {
      return 2;
    }
    if (normalized.contains('third') || normalized.contains('term 3')) return 3;
    return null;
  }
}

class ReportPrintPackageOptions {
  const ReportPrintPackageOptions({
    required this.totalStudents,
    required this.readyReports,
    required this.excludedReports,
    required this.householdCount,
    required this.classCount,
    required this.unassignedHouseholdCount,
    required this.students,
  });

  factory ReportPrintPackageOptions.fromJson(Map<String, dynamic> json) =>
      ReportPrintPackageOptions(
        totalStudents: AssessmentApiClient._int(json['totalStudents']) ?? 0,
        readyReports: AssessmentApiClient._int(json['readyReports']) ?? 0,
        excludedReports: AssessmentApiClient._int(json['excludedReports']) ?? 0,
        householdCount: AssessmentApiClient._int(json['householdCount']) ?? 0,
        classCount: AssessmentApiClient._int(json['classCount']) ?? 0,
        unassignedHouseholdCount:
            AssessmentApiClient._int(json['unassignedHouseholdCount']) ?? 0,
        students: AssessmentApiClient._list(json['students'])
            .map(AssessmentApiClient._map)
            .map(ReportPrintPackageStudent.fromJson)
            .where((student) => student.customStudentId.isNotEmpty)
            .toList(),
      );

  final int totalStudents;
  final int readyReports;
  final int excludedReports;
  final int householdCount;
  final int classCount;
  final int unassignedHouseholdCount;
  final List<ReportPrintPackageStudent> students;
}

class ReportPrintPackageStudent {
  const ReportPrintPackageStudent({
    required this.customStudentId,
    required this.studentName,
    required this.gradeLevelId,
    required this.gradeLevelName,
    required this.streamId,
    required this.className,
    required this.householdId,
    required this.householdName,
    required this.ready,
    required this.readinessLabel,
  });

  factory ReportPrintPackageStudent.fromJson(Map<String, dynamic> json) =>
      ReportPrintPackageStudent(
        customStudentId: AssessmentApiClient._string(json['customStudentId']),
        studentName: AssessmentApiClient._string(json['studentName']),
        gradeLevelId: AssessmentApiClient._int(json['gradeLevelId']),
        gradeLevelName: AssessmentApiClient._string(json['gradeLevelName']),
        streamId: AssessmentApiClient._int(json['streamId']),
        className: AssessmentApiClient._string(json['className']),
        householdId: AssessmentApiClient._int(json['householdId']),
        householdName: AssessmentApiClient._string(json['householdName']),
        ready: json['ready'] == true,
        readinessLabel: AssessmentApiClient._string(json['readinessLabel']),
      );

  final String customStudentId;
  final String studentName;
  final int? gradeLevelId;
  final String gradeLevelName;
  final int? streamId;
  final String className;
  final int? householdId;
  final String householdName;
  final bool ready;
  final String readinessLabel;
}

class AssessmentMakeUp {
  const AssessmentMakeUp({
    required this.id,
    required this.date,
    required this.studentIds,
    required this.paperName,
  });

  factory AssessmentMakeUp.fromJson(Map<String, dynamic> json) {
    final date = json['date'];
    return AssessmentMakeUp(
      id: json['id'] as int,
      date: date is List
          ? DateTime(date[0] as int, date[1] as int, date[2] as int)
          : DateTime.parse(date as String),
      studentIds: (json['studentIds'] as List).cast<String>(),
      paperName: json['paperName'] as String? ?? '',
    );
  }

  final int id;
  final DateTime date;
  final List<String> studentIds;
  final String paperName;
}

class AssessmentScoreSheetData {
  const AssessmentScoreSheetData({
    required this.assessment,
    required this.students,
  });

  final Map<String, dynamic> assessment;
  final List<AssessmentStudentScore> students;
}

class AssessmentStudentScore {
  const AssessmentStudentScore({
    required this.studentId,
    required this.firstName,
    required this.lastName,
    required this.score,
    required this.maxScore,
    required this.percentage,
    required this.status,
    required this.remarks,
    this.reportGenerated = false,
    this.reportPublished = false,
    this.correctionStatus = '',
    this.proposedScore,
    this.makeUpId,
  });

  final String studentId;
  final String firstName;
  final String lastName;
  final double? score;
  final double? maxScore;
  final double? percentage;
  final String status;
  final String remarks;
  final bool reportGenerated;
  final bool reportPublished;
  final String correctionStatus;
  final double? proposedScore;
  final int? makeUpId;

  String get name =>
      [firstName, lastName].where((part) => part.trim().isNotEmpty).join(' ');
}

class AssessmentGradingScale {
  const AssessmentGradingScale({
    required this.gradeLevelId,
    required this.gradeLevelName,
    required this.items,
  });

  final int gradeLevelId;
  final String gradeLevelName;
  final List<AssessmentGradingScaleItem> items;
}

class AssessmentGradingScaleItem {
  const AssessmentGradingScaleItem({
    required this.grade,
    required this.descriptor,
    required this.minPercentage,
    required this.maxPercentage,
    required this.displayOrder,
  });

  final String grade;
  final String descriptor;
  final double minPercentage;
  final double maxPercentage;
  final int displayOrder;
}

class AssessmentFormSetup {
  const AssessmentFormSetup({
    required this.streams,
    required this.gradeLevels,
    required this.subjects,
    required this.academicYearId,
    required this.academicYearName,
    required this.termId,
    required this.termName,
    required this.termSequence,
    required this.termClosed,
    this.teachingStartDate,
  });

  final List<AssessmentStreamOption> streams;
  final List<AssessmentGradeLevelOption> gradeLevels;
  final List<AssessmentSubjectOption> subjects;
  final int academicYearId;
  final String academicYearName;
  final int termId;
  final String termName;
  final int termSequence;
  final bool termClosed;
  final DateTime? teachingStartDate;

  bool isCustomClass(int? id, String name) {
    if (id != null && id >= 100000) return true;
    if (gradeLevels.any((grade) => grade.id == id && grade.isCustom)) {
      return true;
    }
    // Older school records may only identify early-years classes by name.
    return RegExp(
      r'cr[eè]che|nurser(?:y|ies)|pre[- ]?basic',
      caseSensitive: false,
    ).hasMatch(name);
  }
}

class AssessmentGradeLevelOption {
  const AssessmentGradeLevelOption({
    required this.id,
    required this.name,
    required this.status,
    this.isCustom = false,
    this.displayOrder = 0,
    this.finalGrade = false,
  });

  final int id;
  final String name;
  final String status;
  final bool isCustom;
  final int displayOrder;
  final bool finalGrade;
}

class AssessmentStreamOption {
  const AssessmentStreamOption({
    required this.id,
    required this.gradeLevelId,
    required this.gradeName,
    required this.streamName,
    required this.studentCount,
  });

  final int id;
  final int gradeLevelId;
  final String gradeName;
  final String streamName;
  final int studentCount;

  String get label {
    final grade = gradeName.trim();
    final stream = streamName.trim();
    if (grade.isEmpty) return stream;
    if (stream.isEmpty) return grade;
    if (stream.toLowerCase().startsWith(grade.toLowerCase())) return stream;
    return '$grade - $stream';
  }
}

class AssessmentSubjectOption {
  const AssessmentSubjectOption({
    required this.id,
    required this.gradeLevelId,
    required this.name,
    this.availableStreamIds = const <int>{},
  });

  final int id;
  final int gradeLevelId;
  final String name;
  final Set<int> availableStreamIds;

  bool isAvailableIn(int? streamId) =>
      streamId == null || availableStreamIds.contains(streamId);
}

class CurriculumIndicatorData {
  const CurriculumIndicatorData({
    required this.id,
    required this.code,
    required this.description,
    required this.strand,
    required this.substrand,
  });

  final int? id;
  final String code;
  final String description;
  final String strand;
  final String substrand;
}

class EvaluationChangedException extends AssessmentApiException {
  const EvaluationChangedException(super.message, this.studentIds)
    : super(statusCode: 409);
  final Set<String> studentIds;
}

class AssessmentApiException implements Exception {
  const AssessmentApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}
