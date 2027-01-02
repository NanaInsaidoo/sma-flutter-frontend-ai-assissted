import 'package:flutter/material.dart' show DateTimeRange;
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../config/api_config.dart';
import '../domain/class_requirement_models.dart';
import '../domain/fee_models.dart';
import '../domain/waiver_application_models.dart';

class FeeApiClient {
  FeeApiClient({
    required this.accessToken,
    this.onRefreshAccessToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  static const String baseUrl = ApiConfig.baseUrl;

  String? accessToken;
  final Future<String?> Function()? onRefreshAccessToken;
  final http.Client _client;

  Future<FeeSummary> getFeesWithStats(String customSchoolId) async {
    final response = await _send('GET', '/fees/school/$customSchoolId/stats');
    return FeeSummary.fromJson(_decodeMap(response));
  }

  Future<FeeSummary> getFeesByGradeWithStats({
    required String customSchoolId,
    required int gradeLevelId,
  }) async {
    final response = await _send(
      'GET',
      '/fees/school/$customSchoolId/grade/$gradeLevelId/stats',
    );
    return FeeSummary.fromJson(_decodeMap(response));
  }

  Future<List<FeeCategory>> getFeeCategories() async {
    final response = await _send('GET', '/fees/categories');
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(FeeCategory.fromJson)
        .where((category) => category.id > 0 && category.name.trim().isNotEmpty)
        .toList();
  }

  Future<List<FeeGradeLevel>> getSchoolGradeLevels(
    String customSchoolId,
  ) async {
    final response = await _send(
      'GET',
      '/api/grade-levels/school/$customSchoolId',
    );
    return _extractList(_decode(response))
        .whereType<Map<String, dynamic>>()
        .map(FeeGradeLevel.fromJson)
        .where((grade) => grade.id > 0 && grade.name.trim().isNotEmpty)
        .toList();
  }

  Future<CurrentAcademicTerm> getCurrentTerm(String customSchoolId) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/academic-context/current',
    );
    return CurrentAcademicTerm.fromJson(_decodeMap(response));
  }

  Future<List<FeeAcademicTermOption>> getAcademicTerms(
    String customSchoolId,
  ) async {
    final response = await _send(
      'GET',
      '/api/academic-terms?customSchoolId=${Uri.encodeQueryComponent(customSchoolId)}',
    );
    final terms = _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(FeeAcademicTermOption.fromJson)
        .where((term) => term.id > 0)
        .toList();
    terms.sort((left, right) {
      int priority(FeeAcademicTermOption term) {
        if (term.isCurrent) return 0;
        if (term.isPrepared) return 1;
        return 2;
      }

      final byPriority = priority(left).compareTo(priority(right));
      return byPriority != 0 ? byPriority : right.id.compareTo(left.id);
    });
    return terms;
  }

  Future<List<FeeStudent>> getStudents(String customSchoolId) async {
    final response = await _send(
      'GET',
      '/api/students/schools/$customSchoolId/students?statuses=ACTIVE&page=0&size=500',
    );
    return _extractList(_decode(response))
        .whereType<Map<String, dynamic>>()
        .map(FeeStudent.fromJson)
        .where((student) => student.customStudentId.trim().isNotEmpty)
        .toList();
  }

  Future<List<FeeAdjustment>> getFeeAdjustments({
    required String customSchoolId,
    required int termId,
  }) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/fee-adjustments?termId=$termId',
    );
    return _extractList(
      _decode(response),
    ).whereType<Map<String, dynamic>>().map(FeeAdjustment.fromJson).toList();
  }

  Future<FeeAdjustment> getApprovalFeeAdjustment(
    String schoolId,
    int adjustmentId,
  ) async {
    final school = Uri.encodeComponent(schoolId);
    final response = await _send(
      'GET',
      '/api/schools/$school/approvals/history/fee-adjustments/$adjustmentId',
    );
    return FeeAdjustment.fromJson(_decodeMap(response));
  }

  Future<FeeAdjustmentsPage> getFeeAdjustmentsPage({
    required String customSchoolId,
    required int termId,
    int page = 0,
    int size = 20,
    String? sortBy,
    bool ascending = false,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/fee-adjustments/paginated', {
        'termId': '$termId',
        'page': '$page',
        'size': '$size',
        if (sortBy != null) 'sortBy': sortBy,
        if (sortBy != null) 'ascending': '$ascending',
      }),
    );
    return FeeAdjustmentsPage.fromJson(_decodeMap(response));
  }

  Future<FeeAdjustment> createFeeAdjustment({
    required String customSchoolId,
    required String customStudentId,
    required int termId,
    required int feeId,
    required double amount,
    required String description,
    String status = 'PENDING',
    int? approverId,
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/fee-adjustments',
      body: {
        'customStudentId': customStudentId,
        'termId': termId,
        'feeId': feeId,
        'amount': amount,
        'description': description.trim(),
        'status': status,
        if (approverId != null) 'approverId': approverId,
      },
    );
    return FeeAdjustment.fromJson(_decodeMap(response));
  }

  Future<List<FeeAdjustmentApprover>> getFeeAdjustmentApprovers(
    String customSchoolId,
  ) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/fee-adjustments/approvers',
    );
    return _extractList(_decode(response))
        .whereType<Map<String, dynamic>>()
        .map(FeeAdjustmentApprover.fromJson)
        .toList();
  }

  Future<FeeAdjustment> performFeeAdjustmentAction({
    required String customSchoolId,
    required int adjustmentId,
    required String action,
    required String reason,
    int? approverId,
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/fee-adjustments/$adjustmentId/actions',
      body: {
        'action': action,
        'reason': reason.trim(),
        if (approverId != null) 'approverId': approverId,
      },
    );
    return FeeAdjustment.fromJson(_decodeMap(response));
  }

  Future<FeeAdjustment> updateFeeAdjustment({
    required String customSchoolId,
    required int adjustmentId,
    double? amount,
    String? description,
    String? status,
    int? feeId,
    String? changeReason,
  }) async {
    final response = await _send(
      'PUT',
      '/api/schools/$customSchoolId/fee-adjustments/$adjustmentId',
      body: {
        'id': adjustmentId,
        if (amount != null) 'amount': amount,
        if (description != null) 'description': description.trim(),
        if (status != null) 'status': status,
        if (feeId != null) 'feeId': feeId,
        if (changeReason?.trim().isNotEmpty == true)
          'changeReason': changeReason!.trim(),
      },
    );
    return FeeAdjustment.fromJson(_decodeMap(response));
  }

  Future<void> deleteFeeAdjustment({
    required String customSchoolId,
    required int adjustmentId,
  }) async {
    await _send(
      'DELETE',
      '/api/schools/$customSchoolId/fee-adjustments/$adjustmentId',
    );
  }

  Future<FeeManagementOverview> getFeeManagementOverview({
    required String customSchoolId,
    int? termId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/fee-management/overview', {
        if (termId != null && termId > 0) 'termId': '$termId',
      }),
    );
    return FeeManagementOverview.fromJson(_decodeMap(response));
  }

  Future<FeeStudentFeesPage> getFeeManagementStudents({
    required String customSchoolId,
    int? termId,
    int? gradeLevelId,
    String? paymentStatus,
    String? search,
    int page = 0,
    int size = 50,
    String? sortBy,
    bool ascending = true,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/fee-management/students', {
        if (termId != null && termId > 0) 'termId': '$termId',
        if (gradeLevelId != null && gradeLevelId > 0)
          'gradeLevelId': '$gradeLevelId',
        if (paymentStatus != null && paymentStatus.trim().isNotEmpty)
          'paymentStatus': paymentStatus.trim(),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        'page': '$page',
        'size': '$size',
        if (sortBy != null) 'sortBy': sortBy,
        if (sortBy != null) 'ascending': '$ascending',
      }),
    );
    return FeeStudentFeesPage.fromJson(_decodeMap(response));
  }

  Future<FeeStudentAccount> getStudentFeeAccount({
    required String customSchoolId,
    required String customStudentId,
    required int academicTermId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery(
        '/api/schools/$customSchoolId/students/$customStudentId/fee-account',
        {'academicTermId': '$academicTermId'},
      ),
    );
    return FeeStudentAccount.fromJson(_decodeMap(response));
  }

  Future<List<FeeClassCollectionSummary>> getFeeManagementClasses({
    required String customSchoolId,
    int? termId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/fee-management/classes', {
        if (termId != null && termId > 0) 'termId': '$termId',
      }),
    );
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(FeeClassCollectionSummary.fromJson)
        .toList();
  }

  Future<List<FeeClassStructure>> getFeeStructuresForTerm({
    required String customSchoolId,
    int? termId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/fee-structures', {
        if (termId != null && termId > 0) 'academicTermId': '$termId',
      }),
    );
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(FeeClassStructure.fromJson)
        .toList();
  }

  Future<List<FeeStreamOption>> getFeeStreams(String customSchoolId) async {
    final response = await _send(
      'GET',
      '/api/grade-levels/school/${Uri.encodeComponent(customSchoolId)}/all-streams',
    );
    return _extractList(_decode(response))
        .whereType<Map<String, dynamic>>()
        .map(
          (json) => FeeStreamOption(
            id: _number(json['streamId'] ?? json['id']).toInt(),
            name:
                '${json['streamName'] ?? json['name'] ?? json['section'] ?? ''}',
            gradeLevelId: _number(
              json['gradeLevelId'] ?? json['schoolGradeLevelId'],
            ).toInt(),
            gradeName:
                '${json['gradeLevelName'] ?? json['gradeName'] ?? 'Class'}',
            active:
                json['isActive'] != false &&
                '${json['status'] ?? ''}'.toUpperCase() != 'INACTIVE',
            studentCount: _number(
              json['enrolled'] ?? json['studentCount'] ?? json['totalStudents'],
            ).toInt(),
          ),
        )
        .where((stream) => stream.id > 0 && stream.name.trim().isNotEmpty)
        .toList();
  }

  Future<List<FeeMasterItem>> getFeeMasterItems(String customSchoolId) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/fee-master',
    );
    return _decodeList(
      response,
    ).whereType<Map<String, dynamic>>().map(FeeMasterItem.fromJson).toList();
  }

  Future<FeeMasterItem> saveFeeMasterItem({
    required String customSchoolId,
    required int itemId,
    required String code,
    required String itemName,
    required String category,
    required String description,
    required bool active,
    String? changeReason,
  }) async {
    final response = await _send(
      itemId > 0 ? 'PUT' : 'POST',
      itemId > 0
          ? '/api/schools/$customSchoolId/fee-master/$itemId'
          : '/api/schools/$customSchoolId/fee-master',
      body: {
        'code': code.trim(),
        'itemName': itemName.trim(),
        'category': category.trim(),
        'description': description.trim(),
        'active': active,
        if (changeReason != null && changeReason.trim().isNotEmpty)
          'changeReason': changeReason.trim(),
      },
    );
    return FeeMasterItem.fromJson(_decodeMap(response));
  }

  Future<List<FeeApprover>> getFeeApprovers(String customSchoolId) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/fee-structures/approvers',
    );
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(FeeApprover.fromJson)
        .where((approver) => approver.id > 0)
        .toList();
  }

  Future<FeeWorkflowSummary> getFeeWorkflowSummary({
    required String customSchoolId,
    required int academicTermId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery(
        '/api/schools/$customSchoolId/fee-structures/workflow-summary',
        {
          'academicTermId': '$academicTermId',
          // Workflow counts must reflect the action that just completed. A
          // unique query value prevents browsers and proxies from reusing a
          // stale GET response after approve, reject, withdraw or publish.
          '_refresh': '${DateTime.now().microsecondsSinceEpoch}',
        },
      ),
    );
    return FeeWorkflowSummary.fromJson(_decodeMap(response));
  }

  Future<FeeClassStructure> saveFeeStructure({
    required String customSchoolId,
    required int structureId,
    required int gradeLevelId,
    required int streamId,
    required int termId,
    required List<FeeStructureItem> feeItems,
    String? revisionReason,
  }) async {
    final items = feeItems.indexed.map((entry) {
      final item = entry.$2;
      return {
        if (item.feeId > 0) 'itemId': item.feeId,
        'feeMasterItemId': item.feeMasterItemId,
        'feeName': item.feeName.trim(),
        if (item.category.trim().isNotEmpty) 'category': item.category.trim(),
        'amount': item.amount,
        if (item.description.trim().isNotEmpty)
          'description': item.description.trim(),
        if (item.dueDate != null) 'dueDate': _dateOnlyValue(item.dueDate!),
        'displayOrder': entry.$1,
        'active': item.status.trim().toUpperCase() != 'INACTIVE',
        'mandatory': item.mandatory,
        if (item.instructions.trim().isNotEmpty)
          'instructions': item.instructions.trim(),
      };
    }).toList();
    final response = await _send(
      structureId > 0 ? 'PUT' : 'POST',
      structureId > 0
          ? '/api/schools/$customSchoolId/fee-structures/$structureId'
          : '/api/schools/$customSchoolId/fee-structures',
      body: structureId > 0
          ? {
              'feeItems': items,
              if (revisionReason != null && revisionReason.trim().isNotEmpty)
                'revisionReason': revisionReason.trim(),
            }
          : {
              'academicTermId': termId,
              'gradeLevelId': gradeLevelId,
              'streamId': streamId,
              if (revisionReason != null && revisionReason.trim().isNotEmpty)
                'revisionReason': revisionReason.trim(),
              'feeItems': items,
            },
    );
    return FeeClassStructure.fromJson(_decodeMap(response));
  }

  Future<FeeClassStructure> submitFeeStructure({
    required String customSchoolId,
    required int structureId,
    required int approverId,
    String note = '',
  }) async => FeeClassStructure.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/fee-structures/$structureId/submit',
        body: {
          'approverId': approverId,
          if (note.trim().isNotEmpty) 'note': note.trim(),
        },
      ),
    ),
  );

  Future<FeeClassStructure> withdrawFeeStructure({
    required String customSchoolId,
    required int structureId,
  }) async => FeeClassStructure.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/fee-structures/$structureId/withdraw',
      ),
    ),
  );

  Future<FeeClassStructure> approveFeeStructure({
    required String customSchoolId,
    required int structureId,
    String expectedUpdatedAt = '',
  }) async => FeeClassStructure.fromJson(
    _decodeMap(
      await _send(
        'POST',
        _withQuery(
          '/api/schools/$customSchoolId/fee-structures/$structureId/approve',
          {
            if (expectedUpdatedAt.isNotEmpty)
              'expectedUpdatedAt': expectedUpdatedAt,
          },
        ),
      ),
    ),
  );

  Future<FeeClassStructure> rejectFeeStructure({
    required String customSchoolId,
    required int structureId,
    required String reason,
  }) async => FeeClassStructure.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/fee-structures/$structureId/reject',
        body: {'reason': reason.trim()},
      ),
    ),
  );

  Future<FeeCopyResult> copyFeeStructureItems({
    required String customSchoolId,
    required int structureId,
    required List<int> itemIds,
    required List<int> targetStreamIds,
    required bool overwrite,
    required bool preview,
    String? reason,
  }) async => FeeCopyResult.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/fee-structures/$structureId/copy${preview ? '/preview' : ''}',
        body: {
          'itemIds': itemIds,
          'targetStreamIds': targetStreamIds,
          'overwrite': overwrite,
          if (reason != null && reason.trim().isNotEmpty)
            'reason': reason.trim(),
        },
      ),
    ),
  );

  Future<FeeMasterItem> submitFeeMasterItem({
    required String customSchoolId,
    required int itemId,
    required int approverId,
  }) async => FeeMasterItem.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/fee-master/$itemId/submit',
        body: {'approverId': approverId},
      ),
    ),
  );

  Future<FeeMasterItem> withdrawFeeMasterItem({
    required String customSchoolId,
    required int itemId,
  }) async => FeeMasterItem.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/fee-master/$itemId/withdraw',
      ),
    ),
  );

  Future<FeeMasterItem> approveFeeMasterItem({
    required String customSchoolId,
    required int itemId,
  }) async => FeeMasterItem.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/fee-master/$itemId/approve',
      ),
    ),
  );

  Future<FeeMasterItem> rejectFeeMasterItem({
    required String customSchoolId,
    required int itemId,
    required String reason,
  }) async => FeeMasterItem.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/fee-master/$itemId/reject',
        body: {'reason': reason.trim()},
      ),
    ),
  );

  Future<FeeClassStructure> publishFeeStructure({
    required String customSchoolId,
    required int structureId,
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/fee-structures/$structureId/publish',
    );
    return FeeClassStructure.fromJson(_decodeMap(response));
  }

  Future<void> deleteFeeStructure({
    required String customSchoolId,
    required int structureId,
  }) async {
    await _send(
      'DELETE',
      '/api/schools/$customSchoolId/fee-structures/$structureId',
    );
  }

  Future<List<ClassRequirementGroup>> getClassRequirements({
    required String customSchoolId,
    required int academicTermId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/class-requirements', {
        'academicTermId': '$academicTermId',
      }),
    );
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(ClassRequirementGroup.fromJson)
        .toList();
  }

  Future<RequirementCompletionSummary> getRequirementCompletion({
    required String customSchoolId,
    required int academicTermId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/class-requirements/completion', {
        'academicTermId': '$academicTermId',
      }),
    );
    return RequirementCompletionSummary.fromJson(_decodeMap(response));
  }

  Future<ClassRequirementGroup> createClassRequirement({
    required String customSchoolId,
    required int academicTermId,
    required int gradeLevelId,
    List<ClassRequirementItem> items = const [],
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/class-requirements',
      body: {
        'academicTermId': academicTermId,
        'gradeLevelId': gradeLevelId,
        'items': items.indexed
            .map((entry) => entry.$2.toRequestJson(entry.$1))
            .toList(),
      },
    );
    return ClassRequirementGroup.fromJson(_decodeMap(response));
  }

  Future<ClassRequirementGroup> updateClassRequirement({
    required String customSchoolId,
    required int requirementId,
    required List<ClassRequirementItem> items,
    String? revisionReason,
  }) async {
    final response = await _send(
      'PUT',
      '/api/schools/$customSchoolId/class-requirements/$requirementId',
      body: {
        'items': items.indexed
            .map((entry) => entry.$2.toRequestJson(entry.$1))
            .toList(),
        if (revisionReason != null && revisionReason.trim().isNotEmpty)
          'revisionReason': revisionReason.trim(),
      },
    );
    return ClassRequirementGroup.fromJson(_decodeMap(response));
  }

  Future<ClassRequirementGroup> startClassRequirementRevision({
    required String customSchoolId,
    required int requirementId,
  }) async => ClassRequirementGroup.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/class-requirements/$requirementId/revision',
      ),
    ),
  );

  Future<ClassRequirementGroup> rebaseClassRequirementDraft({
    required String customSchoolId,
    required int requirementId,
  }) async => ClassRequirementGroup.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/class-requirements/$requirementId/rebase',
      ),
    ),
  );

  Future<List<FeeApprover>> getClassRequirementApprovers(
    String customSchoolId,
  ) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/class-requirements/approvers',
    );
    return _decodeList(
      response,
    ).whereType<Map<String, dynamic>>().map(FeeApprover.fromJson).toList();
  }

  Future<ClassRequirementGroup> submitClassRequirement({
    required String customSchoolId,
    required int requirementId,
    required int approverId,
    String note = '',
  }) async => ClassRequirementGroup.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/class-requirements/$requirementId/submit',
        body: {
          'approverId': approverId,
          if (note.trim().isNotEmpty) 'note': note.trim(),
        },
      ),
    ),
  );

  Future<ClassRequirementGroup> withdrawClassRequirement({
    required String customSchoolId,
    required int requirementId,
  }) async => ClassRequirementGroup.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/class-requirements/$requirementId/withdraw',
      ),
    ),
  );

  Future<ClassRequirementGroup> approveClassRequirement({
    required String customSchoolId,
    required int requirementId,
  }) async => ClassRequirementGroup.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/class-requirements/$requirementId/approve',
      ),
    ),
  );

  Future<ClassRequirementGroup> rejectClassRequirement({
    required String customSchoolId,
    required int requirementId,
    required String reason,
  }) async => ClassRequirementGroup.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '/api/schools/$customSchoolId/class-requirements/$requirementId/reject',
        body: {'reason': reason.trim()},
      ),
    ),
  );

  Future<ClassRequirementGroup> publishClassRequirement({
    required String customSchoolId,
    required int requirementId,
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/class-requirements/$requirementId/publish',
    );
    return ClassRequirementGroup.fromJson(_decodeMap(response));
  }

  Future<void> deleteClassRequirement({
    required String customSchoolId,
    required int requirementId,
  }) async {
    await _send(
      'DELETE',
      '/api/schools/$customSchoolId/class-requirements/$requirementId',
    );
  }

  Future<List<StudentRequirementProgress>> getClassRequirementStudents({
    required String customSchoolId,
    required int requirementId,
  }) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/class-requirements/$requirementId/students',
    );
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(StudentRequirementProgress.fromJson)
        .toList();
  }

  Future<StudentRequirementProgress> getStudentRequirements({
    required String customSchoolId,
    required String customStudentId,
    required int academicTermId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery(
        '/api/schools/$customSchoolId/students/$customStudentId/requirements',
        {'academicTermId': '$academicTermId'},
      ),
    );
    return StudentRequirementProgress.fromJson(_decodeMap(response));
  }

  Future<StudentRequirementProgress> recordRequirementReceived({
    required String customSchoolId,
    required String customStudentId,
    required int itemId,
    required int receivedQuantity,
  }) async {
    final response = await _send(
      'PUT',
      '/api/schools/$customSchoolId/students/$customStudentId/requirement-items/$itemId',
      body: {'receivedQuantity': receivedQuantity},
    );
    return StudentRequirementProgress.fromJson(_decodeMap(response));
  }

  Future<StudentRequirementProgress> adjustStudentRequirement({
    required String customSchoolId,
    required String customStudentId,
    required int itemId,
    required StudentRequirementAdjustment adjustment,
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/students/$customStudentId/requirement-items/$itemId/adjustments',
      body: adjustment.toRequestJson(),
    );
    return StudentRequirementProgress.fromJson(_decodeMap(response));
  }

  Future<StudentRequirementProgress> addStudentCustomRequirement({
    required String customSchoolId,
    required String customStudentId,
    required int academicTermId,
    required StudentCustomRequirement requirement,
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/students/$customStudentId/requirements',
      body: requirement.toRequestJson(academicTermId),
    );
    return StudentRequirementProgress.fromJson(_decodeMap(response));
  }

  Future<List<StudentCustomRequirement>> getStudentCustomRequirements({
    required String customSchoolId,
    required int academicTermId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/student-requirements', {
        'academicTermId': '$academicTermId',
      }),
    );
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(StudentCustomRequirement.fromJson)
        .toList();
  }

  Future<List<StudentRequirementCandidate>> getStudentRequirementCandidates({
    required String customSchoolId,
  }) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/student-requirements/students',
    );
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(StudentRequirementCandidate.fromJson)
        .toList();
  }

  Future<StudentCustomRequirement> updateStudentCustomRequirement({
    required String customSchoolId,
    required int requirementId,
    required int academicTermId,
    required StudentCustomRequirement requirement,
  }) async {
    final response = await _send(
      'PUT',
      '/api/schools/$customSchoolId/student-requirements/$requirementId',
      body: requirement.toRequestJson(academicTermId),
    );
    return StudentCustomRequirement.fromJson(_decodeMap(response));
  }

  Future<void> deleteStudentCustomRequirement({
    required String customSchoolId,
    required int requirementId,
  }) async {
    await _send(
      'DELETE',
      '/api/schools/$customSchoolId/student-requirements/$requirementId',
    );
  }

  Future<List<FeeApprover>> getStudentRequirementApprovers(
    String customSchoolId,
  ) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/student-requirements/approvers',
    );
    return _decodeList(
      response,
    ).whereType<Map<String, dynamic>>().map(FeeApprover.fromJson).toList();
  }

  Future<StudentCustomRequirement> submitStudentCustomRequirement({
    required String customSchoolId,
    required int requirementId,
    required int approverId,
    String note = '',
  }) => _studentRequirementAction(
    customSchoolId: customSchoolId,
    requirementId: requirementId,
    action: 'submit',
    body: {'approverId': approverId, 'note': note.trim()},
  );

  Future<StudentCustomRequirement> withdrawStudentCustomRequirement({
    required String customSchoolId,
    required int requirementId,
  }) => _studentRequirementAction(
    customSchoolId: customSchoolId,
    requirementId: requirementId,
    action: 'withdraw',
  );

  Future<StudentCustomRequirement> approveStudentCustomRequirement({
    required String customSchoolId,
    required int requirementId,
  }) => _studentRequirementAction(
    customSchoolId: customSchoolId,
    requirementId: requirementId,
    action: 'approve',
  );

  Future<StudentCustomRequirement> rejectStudentCustomRequirement({
    required String customSchoolId,
    required int requirementId,
    required String reason,
  }) => _studentRequirementAction(
    customSchoolId: customSchoolId,
    requirementId: requirementId,
    action: 'reject',
    body: {'reason': reason.trim()},
  );

  Future<StudentCustomRequirement> recordStudentCustomRequirementReceived({
    required String customSchoolId,
    required int requirementId,
    required int receivedQuantity,
  }) async {
    final response = await _send(
      'PUT',
      '/api/schools/$customSchoolId/student-requirements/$requirementId/received',
      body: {'receivedQuantity': receivedQuantity},
    );
    return StudentCustomRequirement.fromJson(_decodeMap(response));
  }

  Future<StudentCustomRequirement> _studentRequirementAction({
    required String customSchoolId,
    required int requirementId,
    required String action,
    Map<String, dynamic>? body,
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/student-requirements/$requirementId/$action',
      body: body,
    );
    return StudentCustomRequirement.fromJson(_decodeMap(response));
  }

  Future<List<PriorTermRequirement>> getPriorTermRequirements({
    required String customSchoolId,
  }) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/requirement-arrears',
    );
    return _extractList(_decode(response))
        .whereType<Map<String, dynamic>>()
        .map(PriorTermRequirement.fromJson)
        .toList();
  }

  Future<PriorTermRequirement> resolvePriorTermRequirement({
    required String customSchoolId,
    required int requirementId,
    required String action,
    int? quantity,
    double? cashAmount,
    DateTime? dueDate,
    required String notes,
    required bool notifyGuardian,
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/requirement-arrears/$requirementId/resolve',
      body: {
        'action': action,
        if (quantity != null) 'quantity': quantity,
        if (cashAmount != null) 'cashAmount': cashAmount,
        if (dueDate != null) 'dueDate': _dateOnlyValue(dueDate),
        'notes': notes.trim(),
        'notifyGuardian': notifyGuardian,
      },
    );
    return PriorTermRequirement.fromJson(_decodeMap(response));
  }

  Future<List<FeeStudentFeeRow>> getFeeManagementArrears({
    required String customSchoolId,
    int? termId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/fee-management/arrears', {
        if (termId != null && termId > 0) 'termId': '$termId',
      }),
    );
    return _decodeList(
      response,
    ).whereType<Map<String, dynamic>>().map(FeeStudentFeeRow.fromJson).toList();
  }

  Future<List<FeeWaiverSummary>> getFeeManagementWaivers({
    required String customSchoolId,
    int? termId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/fee-management/waivers', {
        if (termId != null && termId > 0) 'termId': '$termId',
      }),
    );
    return _decodeList(
      response,
    ).whereType<Map<String, dynamic>>().map(FeeWaiverSummary.fromJson).toList();
  }

  Future<List<FeeWaiverType>> getWaiverTypes({
    required String customSchoolId,
  }) async {
    final response = await _send(
      'GET',
      '/api/schools/$customSchoolId/waiver-types',
    );
    return _decodeList(
      response,
    ).whereType<Map<String, dynamic>>().map(FeeWaiverType.fromJson).toList();
  }

  Future<FeeWaiverType> saveWaiverType({
    required String customSchoolId,
    int? waiverTypeId,
    required String name,
    required String description,
    required String valueType,
    required double defaultValue,
    required String scope,
    List<int>? feeMasterItemIds,
    String? adjustmentType,
  }) async {
    final editing = waiverTypeId != null && waiverTypeId > 0;
    final response = await _send(
      editing ? 'PUT' : 'POST',
      editing
          ? '/api/schools/$customSchoolId/waiver-types/$waiverTypeId'
          : '/api/schools/$customSchoolId/waiver-types',
      body: {
        'name': name.trim(),
        if (description.trim().isNotEmpty) 'description': description.trim(),
        'valueType': valueType,
        'defaultValue': defaultValue,
        'scope': scope,
        if (adjustmentType != null) 'adjustmentType': adjustmentType,
        if (feeMasterItemIds != null) 'feeMasterItemIds': feeMasterItemIds,
      },
    );
    return FeeWaiverType.fromJson(_decodeMap(response));
  }

  String _waiverApplicationsPath(String schoolId) =>
      '/api/schools/$schoolId/waiver-applications';

  Future<WaiverApplicationOptions> getWaiverApplicationOptions(
    String schoolId,
  ) async => WaiverApplicationOptions.fromJson(
    _decodeMap(
      await _send('GET', '${_waiverApplicationsPath(schoolId)}/options'),
    ),
  );

  Future<List<WaiverApplication>> getWaiverApplications(
    String schoolId,
    int termId,
  ) async => _decodeList(
    await _send(
      'GET',
      _withQuery(_waiverApplicationsPath(schoolId), {
        'academicTermId': '$termId',
      }),
    ),
  ).whereType<Map<String, dynamic>>().map(WaiverApplication.fromJson).toList();

  Future<WaiverApplication> getWaiverApplication(
    String schoolId,
    int id,
  ) async => WaiverApplication.fromJson(
    _decodeMap(await _send('GET', '${_waiverApplicationsPath(schoolId)}/$id')),
  );

  Future<List<WaiverApplication>> getWaiverApplicationHistory(
    String schoolId,
    int id,
  ) async => _decodeList(
    await _send('GET', '${_waiverApplicationsPath(schoolId)}/$id/history'),
  ).whereType<Map<String, dynamic>>().map(WaiverApplication.fromJson).toList();

  Future<WaiverApplicationPreview> previewWaiverApplication(
    String schoolId,
    WaiverApplicationDraft draft,
  ) async => WaiverApplicationPreview.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '${_waiverApplicationsPath(schoolId)}/preview',
        body: draft.toJson(),
      ),
    ),
  );

  Future<WaiverApplication> submitWaiverApplication(
    String schoolId,
    WaiverApplicationDraft draft,
    String token,
    int approverId,
  ) async => WaiverApplication.fromJson(
    _decodeMap(
      await _send(
        'POST',
        _waiverApplicationsPath(schoolId),
        body: {
          'draft': draft.toJson(),
          'previewToken': token,
          'approverId': approverId,
        },
      ),
    ),
  );

  Future<WaiverApplication> decideWaiverApplication(
    String schoolId,
    int id,
    String action,
    int version,
    String reason,
  ) async => WaiverApplication.fromJson(
    _decodeMap(
      await _send(
        'POST',
        '${_waiverApplicationsPath(schoolId)}/$id/actions',
        body: {'action': action, 'version': version, 'reason': reason},
      ),
    ),
  );

  Future<void> deleteWaiverType({
    required String customSchoolId,
    required int waiverTypeId,
  }) async {
    await _send(
      'DELETE',
      '/api/schools/$customSchoolId/waiver-types/$waiverTypeId',
    );
  }

  Future<List<FeeWaiverAssignment>> getStudentWaivers({
    required String customSchoolId,
    required int academicTermId,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/schools/$customSchoolId/student-waivers', {
        'academicTermId': '$academicTermId',
      }),
    );
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(FeeWaiverAssignment.fromJson)
        .toList();
  }

  Future<FeeWaiverAssignment> saveStudentWaiver({
    required String customSchoolId,
    required String customStudentId,
    int? waiverId,
    required int academicTermId,
    required int waiverTypeId,
    double? value,
    required List<int> assessmentIds,
    required String reason,
  }) async {
    final editing = waiverId != null && waiverId > 0;
    final response = await _send(
      editing ? 'PUT' : 'POST',
      editing
          ? '/api/schools/$customSchoolId/students/$customStudentId/waivers/$waiverId'
          : '/api/schools/$customSchoolId/students/$customStudentId/waivers',
      body: {
        'academicTermId': academicTermId,
        'waiverTypeId': waiverTypeId,
        if (value != null) 'value': value,
        'assessmentIds': assessmentIds,
        'reason': reason.trim(),
      },
    );
    return FeeWaiverAssignment.fromJson(_decodeMap(response));
  }

  Future<FeeWaiverAssignment> revokeStudentWaiver({
    required String customSchoolId,
    required String customStudentId,
    required int waiverId,
  }) async {
    final response = await _send(
      'DELETE',
      '/api/schools/$customSchoolId/students/$customStudentId/waivers/$waiverId',
    );
    return FeeWaiverAssignment.fromJson(_decodeMap(response));
  }

  Future<FeeWaiverAssignment> performStudentWaiverAction({
    required String customSchoolId,
    required int waiverId,
    required String action,
    String? reason,
    int? approverId,
  }) async {
    final response = await _send(
      'POST',
      '/api/schools/$customSchoolId/student-waivers/$waiverId/actions',
      body: {
        'action': action.trim().toUpperCase(),
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        if (approverId != null) 'approverId': approverId,
      },
    );
    return FeeWaiverAssignment.fromJson(_decodeMap(response));
  }

  Future<List<FeePaymentMethod>> getPaymentMethods() async {
    final response = await _send('GET', '/api/lookup/payment-methods');
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(FeePaymentMethod.fromJson)
        .where((method) => method.id > 0 && method.method.trim().isNotEmpty)
        .toList();
  }

  Future<HouseholdPaymentOptions> getHouseholdPaymentOptions({
    required String customSchoolId,
    required int householdId,
    required int termId,
  }) async {
    final response = await _send(
      'GET',
      '/api/payments/schools/$customSchoolId/households/$householdId/allocation-options?termId=$termId',
    );
    return HouseholdPaymentOptions.fromJson(_decodeMap(response));
  }

  Future<HouseholdPaymentStudent> getStudentPaymentOptions({
    required String customSchoolId,
    required String customStudentId,
    required int termId,
  }) async {
    final response = await _send(
      'GET',
      '/api/payments/schools/$customSchoolId/students/$customStudentId/allocation-options?termId=$termId',
    );
    return HouseholdPaymentStudent.fromJson(_decodeMap(response));
  }

  Future<HouseholdPaymentResult> createHouseholdSplitPayment({
    required String customSchoolId,
    required String idempotencyKey,
    required int householdId,
    required int termId,
    required int paymentMethodId,
    required double amountReceived,
    required String payerName,
    required String receivedBy,
    String? externalReference,
    required List<Map<String, dynamic>> payments,
  }) async {
    final response = await _send(
      'POST',
      '/api/payments/schools/$customSchoolId/households/split',
      body: {
        'idempotencyKey': idempotencyKey,
        'householdId': householdId,
        'termId': termId,
        'paymentMethodId': paymentMethodId,
        'amountReceived': amountReceived,
        'payerName': payerName,
        'receivedBy': receivedBy,
        if (externalReference?.trim().isNotEmpty == true)
          'externalReference': externalReference!.trim(),
        'paymentDate': DateTime.now().toIso8601String(),
        'payments': payments,
      },
    );
    return HouseholdPaymentResult.fromJson(_decodeMap(response));
  }

  Future<({List<Map<String, dynamic>> rows, int total, int pages})>
  paymentHistory({
    required String school,
    required int page,
    required String search,
    int? term,
    DateTimeRange? range,
  }) async {
    final response = await _send(
      'GET',
      _withQuery('/api/payments/school/$school/history', {
        'page': '$page',
        if (search.trim().isNotEmpty) 'query': search.trim(),
        if (term != null) 'termId': '$term',
        if (range != null)
          'from': range.start.toIso8601String().split('T').first,
        if (range != null) 'to': range.end.toIso8601String().split('T').first,
      }),
    );
    final data = _decodeMap(response);
    return (
      rows: (data['content'] as List).cast<Map<String, dynamic>>(),
      total: data['totalElements'] as int,
      pages: data['totalPages'] as int,
    );
  }

  Future<List<int>> downloadPaymentReceipts({
    required String customSchoolId,
    required List<int> paymentIds,
  }) async {
    if (paymentIds.isEmpty) {
      throw const FeeApiException('Select at least one receipt to download.');
    }
    final response = await _send(
      'GET',
      '/api/payments/school/$customSchoolId/receipts.pdf?paymentIds=${paymentIds.join(',')}',
    );
    return response.bodyBytes;
  }

  Future<FeePaymentReceipt> recordPayment(FeePaymentRequest request) async {
    Future<FeePaymentReceipt> submit({
      required bool includeReceiptPhoto,
    }) async {
      final response = await _sendMultipart(
        '/api/payments',
        {
          'customStudentId': request.customStudentId,
          'customSchoolId': request.customSchoolId,
          'payerName': request.payerName,
          'amount': request.amount.toStringAsFixed(2),
          'paymentDate': _dateTimeValue(request.paymentDate),
          'paymentMethodId': '${request.paymentMethodId}',
          'referenceNumber': request.referenceNumber,
          'receivedBy': request.receivedBy,
          'description': request.description,
          'termId': '${request.termId}',
          'assessmentId': '${request.assessmentId}',
          'idempotencyKey': request.idempotencyKey,
          'overpaymentConfirmed': '${request.overpaymentConfirmed}',
          if (request.overpaymentReason?.trim().isNotEmpty == true)
            'overpaymentReason': request.overpaymentReason!.trim(),
          if (request.physicalReceiptNumber.trim().isNotEmpty)
            'receipts[0].receiptNumber': request.physicalReceiptNumber,
          if (request.chequeNumber?.trim().isNotEmpty == true)
            'chequeNumber': request.chequeNumber!.trim(),
          if (request.chequeBank?.trim().isNotEmpty == true)
            'chequeBank': request.chequeBank!.trim(),
          if (request.chequeDate != null)
            'chequeDate': _dateOnlyValue(request.chequeDate!),
        },
        fileBytes: includeReceiptPhoto ? request.receiptPhotoBytes : null,
        fileName: includeReceiptPhoto ? request.receiptPhotoFileName : null,
      );
      return FeePaymentReceipt.fromJson(_decodeMap(response));
    }

    final hasReceiptPhoto =
        (request.receiptPhotoBytes?.isNotEmpty ?? false) &&
        (request.receiptPhotoFileName?.trim().isNotEmpty ?? false);
    return submit(includeReceiptPhoto: hasReceiptPhoto);
  }

  Future<FeeStudentPayment> clearPendingPayment({
    required int paymentId,
    required String notes,
  }) async {
    final response = await _send(
      'POST',
      '/api/payments/$paymentId/verify?verificationNotes=${Uri.encodeQueryComponent(notes.trim())}',
    );
    return FeeStudentPayment.fromJson(_decodeMap(response));
  }

  Future<FeeStudentPayment> rejectPendingPayment({
    required int paymentId,
    required String reason,
  }) async {
    final response = await _send(
      'PUT',
      '/api/payments/$paymentId/status?status=FAILED&statusReason=${Uri.encodeQueryComponent(reason.trim())}',
    );
    return FeeStudentPayment.fromJson(_decodeMap(response));
  }

  Future<List<FeeStudentPayment>> getStudentPayments({
    required String customStudentId,
    int? termId,
  }) async {
    final path = termId != null && termId > 0
        ? '/api/payments/student/$customStudentId/term/$termId'
        : '/api/payments/student/$customStudentId';
    final response = await _send('GET', path);
    return _decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(FeeStudentPayment.fromJson)
        .toList();
  }

  Future<List<PaymentReversal>> getPaymentReversals({
    required String customSchoolId,
    required int paymentId,
  }) async {
    final response = await _send(
      'GET',
      '/api/payments/schools/$customSchoolId/$paymentId/reversals',
    );
    return _decodeList(
      response,
    ).whereType<Map<String, dynamic>>().map(PaymentReversal.fromJson).toList();
  }

  Future<List<PaymentReversal>> getSchoolPaymentReversals({
    required String customSchoolId,
  }) async {
    final response = await _send(
      'GET',
      '/api/payments/schools/$customSchoolId/reversals',
    );
    return _decodeList(
      response,
    ).whereType<Map<String, dynamic>>().map(PaymentReversal.fromJson).toList();
  }

  Future<PaymentReversal> createPaymentReversal({
    required String customSchoolId,
    required int paymentId,
    required String reason,
    int? approverId,
    required bool submitForApproval,
  }) async {
    final response = await _send(
      'POST',
      '/api/payments/schools/$customSchoolId/$paymentId/reversals',
      body: {
        'reason': reason.trim(),
        if (approverId != null) 'approverId': approverId,
        'submitForApproval': submitForApproval,
      },
    );
    return PaymentReversal.fromJson(_decodeMap(response));
  }

  Future<PaymentReversal> performPaymentReversalAction({
    required String customSchoolId,
    required int reversalId,
    required String action,
    required String reason,
    int? approverId,
  }) async {
    final response = await _send(
      'POST',
      '/api/payments/schools/$customSchoolId/reversals/$reversalId/actions',
      body: {
        'action': action,
        'reason': reason.trim(),
        if (approverId != null) 'approverId': approverId,
      },
    );
    return PaymentReversal.fromJson(_decodeMap(response));
  }

  Future<List<int>> downloadPaymentReversalConfirmation({
    required String customSchoolId,
    required int reversalId,
  }) async {
    final response = await _send(
      'GET',
      '/api/payments/schools/$customSchoolId/reversals/$reversalId/confirmation.pdf',
    );
    return response.bodyBytes;
  }

  Future<SchoolFee> createFee(FeeSaveRequest request) async {
    final response = await _send('POST', '/fees', body: request.toJson());
    return SchoolFee.fromJson(_decodeMap(response));
  }

  Future<SchoolFee> updateFee(int feeId, FeeSaveRequest request) async {
    final response = await _send('PUT', '/fees/$feeId', body: request.toJson());
    return SchoolFee.fromJson(_decodeMap(response));
  }

  Future<void> deleteFee({
    required int feeId,
    required String customSchoolId,
    required int gradeLevelId,
  }) async {
    await _send(
      'DELETE',
      '/fees/$feeId/school/$customSchoolId/grade/$gradeLevelId',
    );
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (accessToken == null || accessToken!.isEmpty) {
      throw const FeeApiException('Please sign in again to continue.');
    }

    Future<http.Response> send() {
      final uri = Uri.parse('$baseUrl$path');
      final headers = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $accessToken',
      };
      final encodedBody = body == null ? null : jsonEncode(body);
      return switch (method) {
        'POST' => _client.post(uri, headers: headers, body: encodedBody),
        'PUT' => _client.put(uri, headers: headers, body: encodedBody),
        'DELETE' => _client.delete(uri, headers: headers),
        _ => _client.get(uri, headers: headers),
      }.timeout(const Duration(seconds: 15));
    }

    try {
      var response = await send();
      if ((response.statusCode == 401 || response.statusCode == 403) &&
          onRefreshAccessToken != null) {
        final nextToken = await onRefreshAccessToken!.call();
        if (nextToken != null && nextToken.isNotEmpty) {
          accessToken = nextToken;
          response = await send();
        }
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      throw FeeApiException(_messageFromResponse(response));
    } on TimeoutException {
      throw const FeeApiException(
        'The fee information took too long to load. Please try again.',
      );
    } on FeeApiException {
      rethrow;
    } catch (_) {
      throw const FeeApiException('Unable to reach the fee service right now.');
    }
  }

  Future<http.Response> _sendMultipart(
    String path,
    Map<String, String> fields, {
    List<int>? fileBytes,
    String? fileName,
  }) async {
    if (accessToken == null || accessToken!.isEmpty) {
      throw const FeeApiException('Please sign in again to continue.');
    }

    Future<http.StreamedResponse> send() {
      final request = http.MultipartRequest('POST', Uri.parse('$baseUrl$path'));
      request.headers['Authorization'] = 'Bearer $accessToken';
      request.fields.addAll(
        fields.map((key, value) => MapEntry(key, value.trim())),
      );
      if (fileBytes != null && fileBytes.isNotEmpty && fileName != null) {
        request.files.add(
          http.MultipartFile.fromBytes(
            'receipts[0].photo',
            fileBytes,
            filename: fileName,
            contentType: MediaType.parse(_receiptContentType(fileName)),
          ),
        );
      }
      return _client.send(request).timeout(const Duration(seconds: 20));
    }

    try {
      var streamed = await send();
      if ((streamed.statusCode == 401 || streamed.statusCode == 403) &&
          onRefreshAccessToken != null) {
        final nextToken = await onRefreshAccessToken!.call();
        if (nextToken != null && nextToken.isNotEmpty) {
          accessToken = nextToken;
          streamed = await send();
        }
      }
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      throw FeeApiException(_messageFromResponse(response));
    } on TimeoutException {
      throw const FeeApiException(
        'The payment request took too long. Please try again.',
      );
    } on FeeApiException {
      rethrow;
    } catch (_) {
      throw const FeeApiException(
        'Unable to reach the payment service right now.',
      );
    }
  }

  String _withQuery(String path, Map<String, String> query) {
    if (query.isEmpty) return path;
    final uri = Uri(path: path, queryParameters: query);
    return uri.toString();
  }

  String _receiptContentType(String name) => switch (name
      .split('.')
      .last
      .toLowerCase()) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'bmp' => 'image/bmp',
    'pdf' => 'application/pdf',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    _ => 'application/octet-stream',
  };

  String _dateTimeValue(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)}T${two(date.hour)}:${two(date.minute)}:${two(date.second)}';
  }

  String _dateOnlyValue(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)}';
  }

  dynamic _decode(http.Response response) {
    final body = response.body.trim();
    if (body.isEmpty) return {};
    return jsonDecode(body);
  }

  Map<String, dynamic> _decodeMap(http.Response response) {
    final decoded = _decode(response);
    return decoded is Map<String, dynamic> ? decoded : {};
  }

  List<dynamic> _decodeList(http.Response response) {
    final decoded = _decode(response);
    return _extractList(decoded);
  }

  List<dynamic> _extractList(dynamic decoded) {
    if (decoded is List) return decoded;
    if (decoded is Map<String, dynamic>) {
      final value =
          decoded['content'] ??
          decoded['data'] ??
          decoded['items'] ??
          decoded['results'];
      if (value is List) return value;
      if (value is Map<String, dynamic>) {
        final nested =
            value['content'] ??
            value['data'] ??
            value['items'] ??
            value['results'];
        if (nested is List) return nested;
      }
    }
    return const [];
  }

  num _number(dynamic value) {
    if (value is num) return value;
    return num.tryParse('$value') ?? 0;
  }

  String _messageFromResponse(http.Response response) {
    // Authentication failures may contain low-level JWT diagnostics from the
    // server. Never surface those details in the user interface.
    if (response.statusCode == 401 || response.statusCode == 403) {
      return 'Your session has expired. Please sign in again.';
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        for (final key in ['message', 'error', 'detail']) {
          final value = decoded[key];
          if (value is String && value.trim().isNotEmpty) return value;
        }
      }
    } catch (_) {
      // Use default below.
    }

    return switch (response.statusCode) {
      404 => 'The requested fee information could not be found.',
      >= 500 => 'The fee service is having trouble. Please try again later.',
      _ => 'Could not complete the fee request. Please try again.',
    };
  }
}

class FeeApiException implements Exception {
  const FeeApiException(this.message);
  final String message;

  @override
  String toString() => message;
}
