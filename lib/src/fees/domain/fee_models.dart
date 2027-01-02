class FeeSummary {
  const FeeSummary({
    required this.totalFees,
    required this.activeFees,
    required this.inactiveFees,
    required this.totalAmount,
    required this.fees,
  });

  final int totalFees;
  final int activeFees;
  final int inactiveFees;
  final double totalAmount;
  final List<SchoolFee> fees;

  factory FeeSummary.fromJson(Map<String, dynamic> json) {
    final rawFees = json['fees'];
    return FeeSummary(
      totalFees: _intValue(json['totalFees']),
      activeFees: _intValue(json['activeFees']),
      inactiveFees: _intValue(json['inactiveFees']),
      totalAmount: _doubleValue(json['totalAmount']),
      fees: rawFees is List
          ? rawFees
                .whereType<Map<String, dynamic>>()
                .map(SchoolFee.fromJson)
                .toList()
          : const [],
    );
  }
}

class SchoolFee {
  const SchoolFee({
    required this.feeId,
    required this.gradeLevelId,
    required this.customSchoolId,
    required this.termId,
    required this.feeName,
    required this.amount,
    required this.category,
    required this.description,
    required this.status,
  });

  final int feeId;
  final int gradeLevelId;
  final String customSchoolId;
  final int termId;
  final String feeName;
  final double amount;
  final String category;
  final String description;
  final String status;

  factory SchoolFee.fromJson(Map<String, dynamic> json) {
    return SchoolFee(
      feeId: _intValue(json['feeId']),
      gradeLevelId: _intValue(json['gradeLevelId']),
      customSchoolId: '${json['customSchoolId'] ?? ''}',
      termId: _intValue(json['termId']),
      feeName: '${json['feeName'] ?? ''}',
      amount: _doubleValue(json['amountPaid'] ?? json['amount']),
      category: '${json['category'] ?? ''}',
      description: '${json['description'] ?? ''}',
      status: '${json['status'] ?? ''}',
    );
  }
}

class FeeCategory {
  const FeeCategory({required this.id, required this.name});

  final int id;
  final String name;

  factory FeeCategory.fromJson(Map<String, dynamic> json) {
    return FeeCategory(
      id: _intValue(json['id'] ?? json['schoolFeeCategoryId']),
      name: '${json['name'] ?? json['categoryName'] ?? ''}',
    );
  }
}

class FeeGradeLevel {
  const FeeGradeLevel({
    required this.id,
    required this.curriculumGradeLevelId,
    required this.name,
  });

  /// School-specific grade-level record ID, used by fee setup and requirements.
  final int id;

  /// Shared curriculum grade ID, used by student and reporting filters.
  final int curriculumGradeLevelId;
  final String name;

  factory FeeGradeLevel.fromJson(Map<String, dynamic> json) {
    final nested = json['gradeLevel'];
    final source = nested is Map<String, dynamic> ? nested : json;
    final schoolGradeLevelId = _intValue(
      json['id'] ??
          source['schoolGradeLevelId'] ??
          source['id'] ??
          source['gradeLevelId'],
    );
    return FeeGradeLevel(
      id: schoolGradeLevelId,
      curriculumGradeLevelId: _intValue(
        json['gradeLevelId'] ??
            source['gradeLevelId'] ??
            (nested is Map<String, dynamic> ? source['id'] : null) ??
            schoolGradeLevelId,
      ),
      name:
          '${source['name'] ?? source['gradeName'] ?? source['gradeLevelName'] ?? json['gradeName'] ?? ''}',
    );
  }
}

class CurrentAcademicTerm {
  const CurrentAcademicTerm({required this.id, required this.name});

  final int id;
  final String name;

  factory CurrentAcademicTerm.fromJson(Map<String, dynamic> json) {
    final academicTerm = json['academicTerm'];
    final termSource = academicTerm is Map<String, dynamic>
        ? academicTerm
        : json;
    final termType = termSource['termType'];
    final academicYear = json['academicYear'];
    final termName = termType is Map<String, dynamic>
        ? '${termType['name'] ?? termType['termName'] ?? ''}'
        : '${termSource['name'] ?? termSource['termName'] ?? ''}';
    final yearName = academicYear is Map<String, dynamic>
        ? '${academicYear['year'] ?? academicYear['name'] ?? ''}'
        : '';
    final label = [
      if (termName.trim().isNotEmpty) termName.trim(),
      if (yearName.trim().isNotEmpty) yearName.trim(),
    ].join(' · ');
    return CurrentAcademicTerm(
      id: _intValue(termSource['id'] ?? termSource['termId']),
      name: label.isEmpty ? 'Current term' : label,
    );
  }
}

class FeeAcademicTermOption {
  const FeeAcademicTermOption({
    required this.id,
    required this.termName,
    required this.academicYear,
    required this.status,
    required this.isCurrent,
    this.startDate,
    this.endDate,
  });

  final int id;
  final String termName;
  final String academicYear;
  final String status;
  final bool isCurrent;
  final DateTime? startDate;
  final DateTime? endDate;

  String get label => [
    if (termName.trim().isNotEmpty) termName.trim(),
    if (academicYear.trim().isNotEmpty) academicYear.trim(),
  ].join(' · ');

  bool get isPrepared => status.trim().toUpperCase() == 'PREPARED';

  factory FeeAcademicTermOption.fromJson(Map<String, dynamic> json) {
    String nestedName(Object? value) {
      if (value is Map) {
        return '${value['name'] ?? value['year'] ?? value['termName'] ?? ''}'
            .trim();
      }
      return '${value ?? ''}'.trim();
    }

    final closed = json['isClosed'] == true;
    return FeeAcademicTermOption(
      id: _intValue(json['id'] ?? json['termId']),
      termName: nestedName(json['termType'] ?? json['termName']),
      academicYear: nestedName(json['academicYear']),
      status: '${json['lifecycleStatus'] ?? (closed ? 'CLOSED' : 'ACTIVE')}'
          .trim()
          .toUpperCase(),
      isCurrent: json['isCurrentTerm'] == true,
      startDate: _dateValue(json['startDate']),
      endDate: _dateValue(json['endDate']),
    );
  }
}

class FeeStudent {
  const FeeStudent({
    required this.customStudentId,
    required this.fullName,
    required this.gradeLevelName,
    required this.streamName,
    required this.status,
  });

  final String customStudentId;
  final String fullName;
  final String gradeLevelName;
  final String streamName;
  final String status;

  factory FeeStudent.fromJson(Map<String, dynamic> json) {
    final firstName = '${json['firstName'] ?? ''}'.trim();
    final middleName = '${json['middleName'] ?? ''}'.trim();
    final lastName = '${json['lastName'] ?? json['LastName'] ?? ''}'.trim();
    final name = [
      if (firstName.isNotEmpty) firstName,
      if (middleName.isNotEmpty) middleName,
      if (lastName.isNotEmpty) lastName,
    ].join(' ');
    return FeeStudent(
      customStudentId:
          '${json['customStudentId'] ?? json['studentId'] ?? json['id'] ?? ''}',
      fullName: name.isEmpty
          ? '${json['name'] ?? json['studentName'] ?? 'Unnamed student'}'
          : name,
      gradeLevelName:
          '${json['gradeLevelName'] ?? json['class'] ?? json['className'] ?? ''}',
      streamName: '${json['streamName'] ?? json['section'] ?? ''}',
      status: '${json['status'] ?? ''}',
    );
  }
}

class FeeAdjustment {
  const FeeAdjustment({
    required this.id,
    this.publicId = '',
    required this.customStudentId,
    required this.studentName,
    required this.studentId,
    required this.termId,
    required this.termName,
    required this.feeId,
    required this.feeName,
    required this.adjustmentTypeId,
    required this.adjustmentType,
    required this.amount,
    required this.description,
    required this.status,
    required this.createdByType,
    required this.createdById,
    required this.createdByName,
    required this.createdByRole,
    required this.createdDate,
    required this.updatedByType,
    required this.updatedById,
    required this.updatedByName,
    required this.updatedByRole,
    required this.updatedDate,
    required this.assignedApproverId,
    required this.assignedApproverName,
    required this.history,
  });

  final int id;
  final String publicId;
  final String customStudentId;
  final String studentName;
  final int studentId;
  final int termId;
  final String termName;
  final int feeId;
  final String feeName;
  final int adjustmentTypeId;
  final String adjustmentType;
  final double amount;
  final String description;
  final String status;
  final String createdByType;
  final int createdById;
  final String createdByName;
  final String createdByRole;
  final DateTime? createdDate;
  final String updatedByType;
  final int updatedById;
  final String updatedByName;
  final String updatedByRole;
  final DateTime? updatedDate;
  final int assignedApproverId;
  final String assignedApproverName;
  final List<FeeAdjustmentAction> history;

  factory FeeAdjustment.fromJson(Map<String, dynamic> json) {
    final student = json['student'];
    final fee = json['fee'];
    final type = json['adjustmentType'];
    return FeeAdjustment(
      id: _intValue(json['id'] ?? json['adjustmentId']),
      publicId: '${json['publicId'] ?? ''}',
      customStudentId:
          '${json['customStudentId'] ?? (student is Map ? student['customStudentId'] : '') ?? ''}',
      studentName:
          '${json['studentName'] ?? (student is Map ? student['fullName'] ?? student['name'] : '') ?? ''}',
      studentId: _intValue(json['studentId']),
      termId: _intValue(json['termId']),
      termName: '${json['termName'] ?? ''}',
      feeId: _intValue(json['feeId'] ?? (fee is Map ? fee['feeId'] : null)),
      feeName: '${json['feeName'] ?? (fee is Map ? fee['feeName'] : '') ?? ''}',
      adjustmentTypeId: _intValue(json['adjustmentTypeId']),
      adjustmentType:
          '${type is Map ? type['type'] ?? type['name'] : type ?? ''}',
      amount: _doubleValue(json['amount'] ?? json['adjustmentAmount']),
      description: '${json['description'] ?? json['note'] ?? ''}',
      status: '${json['status'] ?? ''}',
      createdByType: '${json['createdByType'] ?? ''}',
      createdById: _intValue(json['createdById']),
      createdByName: '${json['createdByName'] ?? ''}',
      createdByRole: '${json['createdByRole'] ?? ''}',
      createdDate: _dateValue(json['createdDate'] ?? json['createdAt']),
      updatedByType: '${json['updatedByType'] ?? ''}',
      updatedById: _intValue(json['updatedById']),
      updatedByName: '${json['updatedByName'] ?? ''}',
      updatedByRole: '${json['updatedByRole'] ?? ''}',
      updatedDate: _dateValue(json['updatedDate'] ?? json['updatedAt']),
      assignedApproverId: _intValue(json['assignedApproverId']),
      assignedApproverName: '${json['assignedApproverName'] ?? ''}',
      history: (json['history'] is List ? json['history'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(FeeAdjustmentAction.fromJson)
          .toList(),
    );
  }
}

class FeeAdjustmentApprover {
  const FeeAdjustmentApprover({
    required this.id,
    required this.name,
    required this.role,
  });
  final int id;
  final String name;
  final String role;
  factory FeeAdjustmentApprover.fromJson(Map<String, dynamic> json) =>
      FeeAdjustmentApprover(
        id: _intValue(json['id']),
        name: '${json['name'] ?? ''}',
        role: '${json['role'] ?? ''}',
      );
}

class FeeAdjustmentAction {
  const FeeAdjustmentAction({
    required this.action,
    required this.previousStatus,
    required this.newStatus,
    required this.actorId,
    required this.actorName,
    required this.actorRole,
    required this.actorRoleDisplay,
    required this.reason,
    required this.previousApproverName,
    required this.newApproverName,
    required this.createdAt,
  });
  final String action;
  final String previousStatus;
  final String newStatus;
  final int actorId;
  final String actorName;
  final String actorRole;
  final String actorRoleDisplay;
  final String reason;
  final String previousApproverName;
  final String newApproverName;
  final DateTime? createdAt;
  factory FeeAdjustmentAction.fromJson(Map<String, dynamic> json) =>
      FeeAdjustmentAction(
        action: '${json['action'] ?? ''}',
        previousStatus: '${json['previousStatus'] ?? ''}',
        newStatus: '${json['newStatus'] ?? ''}',
        actorId: _intValue(json['actorId']),
        actorName: '${json['actorName'] ?? ''}',
        actorRole: '${json['actorRole'] ?? ''}',
        actorRoleDisplay: '${json['actorRoleDisplay'] ?? ''}',
        reason: '${json['reason'] ?? ''}',
        previousApproverName: '${json['previousApproverName'] ?? ''}',
        newApproverName: '${json['newApproverName'] ?? ''}',
        createdAt: _dateValue(json['createdAt']),
      );
}

class FeeAdjustmentsPage {
  const FeeAdjustmentsPage({
    required this.content,
    required this.page,
    required this.size,
    required this.totalElements,
    required this.totalPages,
  });

  final List<FeeAdjustment> content;
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;

  factory FeeAdjustmentsPage.fromJson(Map<String, dynamic> json) {
    final rows = json['content'] is List ? json['content'] as List : const [];
    return FeeAdjustmentsPage(
      content: rows
          .whereType<Map>()
          .map(
            (item) => FeeAdjustment.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false),
      page: _intValue(json['number'] ?? json['page']),
      size: _intValue(json['size']),
      totalElements: _intValue(json['totalElements']),
      totalPages: _intValue(json['totalPages']),
    );
  }
}

class FeeSaveRequest {
  const FeeSaveRequest({
    required this.customSchoolId,
    required this.gradeLevelId,
    required this.termId,
    required this.schoolFeeCategoryId,
    required this.feeName,
    required this.amount,
    required this.description,
    required this.status,
  });

  final String customSchoolId;
  final int gradeLevelId;
  final int termId;
  final int schoolFeeCategoryId;
  final String feeName;
  final double amount;
  final String description;
  final String status;

  Map<String, dynamic> toJson() => {
    'customSchoolId': customSchoolId,
    'gradeLevelId': gradeLevelId,
    'termId': termId,
    'schoolFeeCategoryId': schoolFeeCategoryId,
    'feeName': feeName,
    'amount': amount,
    'description': description.trim().isEmpty ? null : description.trim(),
    'status': status,
  };
}

class FeeManagementOverview {
  const FeeManagementOverview({
    required this.termId,
    required this.termName,
    required this.academicYear,
    required this.totalExpected,
    required this.totalCollected,
    required this.outstanding,
    required this.arrearsPriorTerms,
    this.formerOutstanding = 0,
    this.broughtForward = 0,
    required this.totalStudents,
    required this.unpaidOrPartialStudents,
    required this.arrearsStudentCount,
    required this.collectionRate,
    required this.collectionByClass,
    required this.outstandingArrears,
  });

  final int termId;
  final String termName;
  final String academicYear;
  final double totalExpected;
  final double totalCollected;
  final double outstanding;
  final double arrearsPriorTerms;
  final double formerOutstanding;
  final double broughtForward;
  final int totalStudents;
  final int unpaidOrPartialStudents;
  final int arrearsStudentCount;
  final double collectionRate;
  final List<FeeClassCollectionSummary> collectionByClass;
  final List<FeeStudentFeeRow> outstandingArrears;

  factory FeeManagementOverview.fromJson(Map<String, dynamic> json) {
    return FeeManagementOverview(
      termId: _intValue(json['termId']),
      termName: '${json['termName'] ?? 'Current term'}',
      academicYear: '${json['academicYear'] ?? ''}',
      totalExpected: _doubleValue(json['totalExpected']),
      totalCollected: _doubleValue(json['totalCollected']),
      outstanding: _doubleValue(json['outstanding']),
      arrearsPriorTerms: _doubleValue(json['arrearsPriorTerms']),
      formerOutstanding: _doubleValue(json['formerOutstanding']),
      broughtForward: _doubleValue(json['broughtForward']),
      totalStudents: _intValue(json['totalStudents']),
      unpaidOrPartialStudents: _intValue(json['unpaidOrPartialStudents']),
      arrearsStudentCount: _intValue(json['arrearsStudentCount']),
      collectionRate: _doubleValue(json['collectionRate']),
      collectionByClass:
          (json['collectionByClass'] is List
                  ? json['collectionByClass'] as List
                  : const [])
              .whereType<Map<String, dynamic>>()
              .map(FeeClassCollectionSummary.fromJson)
              .toList(),
      outstandingArrears:
          (json['outstandingArrears'] is List
                  ? json['outstandingArrears'] as List
                  : const [])
              .whereType<Map<String, dynamic>>()
              .map(FeeStudentFeeRow.fromJson)
              .toList(),
    );
  }
}

class FeeStudentFeesPage {
  const FeeStudentFeesPage({
    required this.content,
    required this.totalElements,
    required this.totalPages,
    required this.currentPage,
    required this.pageSize,
  });

  final List<FeeStudentFeeRow> content;
  final int totalElements;
  final int totalPages;
  final int currentPage;
  final int pageSize;

  factory FeeStudentFeesPage.fromJson(Map<String, dynamic> json) {
    return FeeStudentFeesPage(
      content: (json['content'] is List ? json['content'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(FeeStudentFeeRow.fromJson)
          .toList(),
      totalElements: _intValue(json['totalElements']),
      totalPages: _intValue(json['totalPages']),
      currentPage: _intValue(json['currentPage']),
      pageSize: _intValue(json['pageSize']),
    );
  }
}

class FeeStudentFeeRow {
  const FeeStudentFeeRow({
    required this.studentId,
    required this.customStudentId,
    required this.studentName,
    required this.gradeLevelId,
    required this.className,
    required this.totalFees,
    required this.totalAdjustments,
    required this.paid,
    required this.balance,
    required this.paymentStatus,
    required this.lastPaymentDate,
  });

  final int studentId;
  final String customStudentId;
  final String studentName;
  final int gradeLevelId;
  final String className;
  final double totalFees;
  final double totalAdjustments;
  final double paid;
  final double balance;
  final String paymentStatus;
  final DateTime? lastPaymentDate;

  factory FeeStudentFeeRow.fromJson(Map<String, dynamic> json) {
    return FeeStudentFeeRow(
      studentId: _intValue(json['studentId']),
      customStudentId: '${json['customStudentId'] ?? ''}',
      studentName: '${json['studentName'] ?? 'Unnamed student'}',
      gradeLevelId: _intValue(json['gradeLevelId']),
      className: '${json['className'] ?? ''}',
      totalFees: _doubleValue(json['totalFees']),
      totalAdjustments: _doubleValue(json['totalAdjustments']),
      paid: _doubleValue(json['paid']),
      balance: _doubleValue(json['balance']),
      paymentStatus: '${json['paymentStatus'] ?? ''}',
      lastPaymentDate: _dateValue(json['lastPaymentDate']),
    );
  }
}

class FeeClassCollectionSummary {
  const FeeClassCollectionSummary({
    required this.gradeLevelId,
    required this.className,
    required this.students,
    required this.expected,
    required this.collected,
    required this.outstanding,
    required this.collectionRate,
  });

  final int gradeLevelId;
  final String className;
  final int students;
  final double expected;
  final double collected;
  final double outstanding;
  final double collectionRate;

  factory FeeClassCollectionSummary.fromJson(Map<String, dynamic> json) {
    return FeeClassCollectionSummary(
      gradeLevelId: _intValue(json['gradeLevelId']),
      className: '${json['className'] ?? ''}',
      students: _intValue(json['students']),
      expected: _doubleValue(json['expected']),
      collected: _doubleValue(json['collected']),
      outstanding: _doubleValue(json['outstanding']),
      collectionRate: _doubleValue(json['collectionRate']),
    );
  }
}

class FeeClassStructure {
  const FeeClassStructure({
    required this.structureId,
    required this.gradeLevelId,
    required this.levelCode,
    required this.fullName,
    required this.studentCount,
    required this.version,
    required this.status,
    required this.totalPerTerm,
    required this.publishedAt,
    required this.feeItems,
    this.streamId = 0,
    this.streamName = '',
    this.customGradeLevelId = 0,
    this.revisionReason = '',
    this.assignedApproverId = 0,
    this.assignedApproverName = '',
    this.submittedBy = '',
    this.submittedAt,
    this.approvedBy = '',
    this.approvedAt,
    this.rejectionReason = '',
    this.hasPublishedVersion = false,
    this.publishedFeeItems = const [],
    this.changePending = false,
    this.createdBy = '',
    this.creatorOwned = false,
    this.updatedAt = '',
  });

  final int structureId;
  final int gradeLevelId;
  final String levelCode;
  final String fullName;
  final int studentCount;
  final int version;
  final String status;
  final double totalPerTerm;
  final DateTime? publishedAt;
  final List<FeeStructureItem> feeItems;
  final int streamId;
  final String streamName;
  final int customGradeLevelId;
  final String revisionReason;
  final int assignedApproverId;
  final String assignedApproverName;
  final String submittedBy;
  final DateTime? submittedAt;
  final String approvedBy;
  final DateTime? approvedAt;
  final String rejectionReason;
  final bool hasPublishedVersion;
  final List<FeeStructureItem> publishedFeeItems;
  final bool changePending;
  final String createdBy;
  final bool creatorOwned;
  final String updatedAt;

  factory FeeClassStructure.fromJson(Map<String, dynamic> json) {
    return FeeClassStructure(
      structureId: _intValue(json['structureId']),
      gradeLevelId: _intValue(json['gradeLevelId']),
      levelCode: '${json['levelCode'] ?? ''}',
      fullName: '${json['fullName'] ?? ''}',
      studentCount: _intValue(json['studentCount']),
      version: _intValue(json['version']),
      status: '${json['status'] ?? ''}',
      totalPerTerm: _doubleValue(json['totalPerTerm']),
      publishedAt: _dateValue(json['publishedAt']),
      feeItems: (json['feeItems'] is List ? json['feeItems'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(FeeStructureItem.fromJson)
          .toList(),
      streamId: _intValue(json['streamId']),
      streamName: '${json['streamName'] ?? ''}',
      customGradeLevelId: _intValue(json['customGradeLevelId']),
      revisionReason: '${json['revisionReason'] ?? ''}',
      assignedApproverId: _intValue(json['assignedApproverId']),
      assignedApproverName: '${json['assignedApproverName'] ?? ''}',
      submittedBy: '${json['submittedBy'] ?? ''}',
      submittedAt: _dateValue(json['submittedAt']),
      approvedBy: '${json['approvedBy'] ?? ''}',
      approvedAt: _dateValue(json['approvedAt']),
      rejectionReason: '${json['rejectionReason'] ?? ''}',
      hasPublishedVersion: json['hasPublishedVersion'] == true,
      publishedFeeItems:
          (json['publishedFeeItems'] is List
                  ? json['publishedFeeItems'] as List
                  : const [])
              .whereType<Map<String, dynamic>>()
              .map(FeeStructureItem.fromJson)
              .toList(),
      changePending: json['changePending'] == true,
      createdBy: '${json['createdBy'] ?? ''}',
      creatorOwned: json['creatorOwned'] == true,
      updatedAt: _approvalTimestamp(json['updatedAt']),
    );
  }
}

class FeeStructureItem {
  const FeeStructureItem({
    required this.feeId,
    required this.categoryId,
    required this.category,
    required this.feeName,
    required this.amount,
    required this.description,
    required this.status,
    required this.dueDate,
    this.feeMasterItemId = 0,
    this.masterCode = '',
    this.mandatory = true,
    this.instructions = '',
    this.itemKey = '',
    this.lifecycleAction = '',
    this.lifecycleAt,
    this.lifecycleBy = '',
  });

  final int feeId;
  final int categoryId;
  final String category;
  final String feeName;
  final double amount;
  final String description;
  final String status;
  final DateTime? dueDate;
  final int feeMasterItemId;
  final String masterCode;
  final bool mandatory;
  final String instructions;
  final String itemKey;
  final String lifecycleAction;
  final DateTime? lifecycleAt;
  final String lifecycleBy;

  String get identityKey => itemKey.isEmpty
      ? (feeMasterItemId > 0 ? 'master:$feeMasterItemId' : 'item:$feeId')
      : itemKey;

  factory FeeStructureItem.fromJson(Map<String, dynamic> json) {
    final active = json['active'];
    return FeeStructureItem(
      feeId: _intValue(json['itemId'] ?? json['feeId']),
      categoryId: _intValue(json['categoryId']),
      category: '${json['category'] ?? ''}',
      feeName: '${json['feeName'] ?? ''}',
      amount: _doubleValue(json['amount']),
      description: '${json['description'] ?? ''}',
      status: json['status'] == null
          ? (active == false ? 'INACTIVE' : 'ACTIVE')
          : '${json['status']}',
      dueDate: _dateValue(json['dueDate']),
      feeMasterItemId: _intValue(json['feeMasterItemId']),
      masterCode: '${json['masterCode'] ?? ''}',
      mandatory: json['mandatory'] != false,
      instructions: '${json['instructions'] ?? ''}',
      itemKey: '${json['itemKey'] ?? ''}',
      lifecycleAction: '${json['lifecycleAction'] ?? ''}',
      lifecycleAt: _dateValue(json['lifecycleAt']),
      lifecycleBy: '${json['lifecycleBy'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
    'feeId': feeId == 0 ? null : feeId,
    'categoryId': categoryId == 0 ? null : categoryId,
    'category': category.trim().isEmpty ? null : category.trim(),
    'feeName': feeName.trim(),
    'amount': amount,
    'description': description.trim().isEmpty ? null : description.trim(),
    'status': status.trim().isEmpty ? 'ACTIVE' : status.trim(),
    'dueDate': dueDate == null ? null : _dateOnly(dueDate!),
    'feeMasterItemId': feeMasterItemId,
    'mandatory': mandatory,
    'instructions': instructions.trim().isEmpty ? null : instructions.trim(),
  };
}

class FeeMasterItem {
  const FeeMasterItem({
    required this.id,
    required this.code,
    required this.itemName,
    required this.category,
    required this.description,
    required this.active,
    required this.status,
    required this.hasApprovedVersion,
    required this.hasPendingChange,
    this.draftCode = '',
    this.draftItemName = '',
    this.draftCategory = '',
    this.draftDescription = '',
    this.draftActive = true,
    this.changeReason = '',
    this.assignedApproverId = 0,
    this.assignedApproverName = '',
    this.rejectionReason = '',
    this.creatorOwned = false,
    this.systemDefined = false,
  });

  final int id;
  final String code;
  final String itemName;
  final String category;
  final String description;
  final bool active;
  final String status;
  final bool hasApprovedVersion;
  final bool hasPendingChange;
  final String draftCode;
  final String draftItemName;
  final String draftCategory;
  final String draftDescription;
  final bool draftActive;
  final String changeReason;
  final int assignedApproverId;
  final String assignedApproverName;
  final String rejectionReason;
  final bool creatorOwned;
  final bool systemDefined;

  String get editableCode => draftCode.trim().isEmpty ? code : draftCode;
  String get editableName =>
      draftItemName.trim().isEmpty ? itemName : draftItemName;
  String get editableCategory =>
      draftCategory.trim().isEmpty ? category : draftCategory;
  String get editableDescription =>
      draftDescription.trim().isEmpty ? description : draftDescription;

  factory FeeMasterItem.fromJson(Map<String, dynamic> json) => FeeMasterItem(
    id: _intValue(json['id']),
    code: '${json['code'] ?? ''}',
    itemName: '${json['itemName'] ?? ''}',
    category: '${json['category'] ?? ''}',
    description: '${json['description'] ?? ''}',
    active: json['active'] != false,
    status: '${json['status'] ?? 'DRAFT'}',
    hasApprovedVersion: json['hasApprovedVersion'] == true,
    hasPendingChange: json['hasPendingChange'] == true,
    draftCode: '${json['draftCode'] ?? ''}',
    draftItemName: '${json['draftItemName'] ?? ''}',
    draftCategory: '${json['draftCategory'] ?? ''}',
    draftDescription: '${json['draftDescription'] ?? ''}',
    draftActive: json['draftActive'] != false,
    changeReason: '${json['changeReason'] ?? ''}',
    assignedApproverId: _intValue(json['assignedApproverId']),
    assignedApproverName: '${json['assignedApproverName'] ?? ''}',
    rejectionReason: '${json['rejectionReason'] ?? ''}',
    creatorOwned: json['creatorOwned'] == true,
    systemDefined: json['systemDefined'] == true,
  );
}

class FeeApprover {
  const FeeApprover({required this.id, required this.name, required this.role});
  final int id;
  final String name;
  final String role;
  factory FeeApprover.fromJson(Map<String, dynamic> json) => FeeApprover(
    id: _intValue(json['id']),
    name: '${json['name'] ?? ''}',
    role: '${json['role'] ?? ''}',
  );
}

class FeeStreamOption {
  const FeeStreamOption({
    required this.id,
    required this.name,
    required this.gradeLevelId,
    required this.gradeName,
    required this.active,
    required this.studentCount,
  });
  final int id;
  final String name;
  final int gradeLevelId;
  final String gradeName;
  final bool active;
  final int studentCount;
}

class FeeWorkflowSummary {
  const FeeWorkflowSummary({
    required this.pendingMyApproval,
    required this.pendingAll,
    required this.masterPendingMyApproval,
    required this.masterPendingAll,
    required this.requiredItemsPendingMyApproval,
    required this.requiredItemsPendingAll,
    required this.myDrafts,
    required this.approvedNotPublished,
    required this.streamsWithoutActiveFees,
    required this.activeStreams,
    required this.activeStreamsWithFees,
  });
  final int pendingMyApproval;
  final int pendingAll;
  final int masterPendingMyApproval;
  final int masterPendingAll;
  final int requiredItemsPendingMyApproval;
  final int requiredItemsPendingAll;
  final int myDrafts;
  final int approvedNotPublished;
  final int streamsWithoutActiveFees;
  final int activeStreams;
  final int activeStreamsWithFees;
  factory FeeWorkflowSummary.fromJson(Map<String, dynamic> json) =>
      FeeWorkflowSummary(
        pendingMyApproval: _intValue(json['pendingMyApproval']),
        pendingAll: _intValue(json['pendingAll']),
        masterPendingMyApproval: _intValue(json['masterPendingMyApproval']),
        masterPendingAll: _intValue(json['masterPendingAll']),
        requiredItemsPendingMyApproval: _intValue(
          json['requiredItemsPendingMyApproval'],
        ),
        requiredItemsPendingAll: _intValue(json['requiredItemsPendingAll']),
        myDrafts: _intValue(json['myDrafts']),
        approvedNotPublished: _intValue(json['approvedNotPublished']),
        streamsWithoutActiveFees: _intValue(json['streamsWithoutActiveFees']),
        activeStreams: _intValue(json['activeStreams']),
        activeStreamsWithFees: _intValue(json['activeStreamsWithFees']),
      );
}

class FeeCopyConflict {
  const FeeCopyConflict({
    required this.streamId,
    required this.streamName,
    required this.gradeName,
    required this.status,
    required this.conflictCount,
  });
  final int streamId;
  final String streamName;
  final String gradeName;
  final String status;
  final int conflictCount;
  factory FeeCopyConflict.fromJson(Map<String, dynamic> json) =>
      FeeCopyConflict(
        streamId: _intValue(json['streamId']),
        streamName: '${json['streamName'] ?? ''}',
        gradeName: '${json['gradeName'] ?? ''}',
        status: '${json['status'] ?? ''}',
        conflictCount: _intValue(json['conflictCount']),
      );
}

class FeeCopyResult {
  const FeeCopyResult({
    required this.requiresConfirmation,
    required this.conflicts,
    required this.draftUpdated,
    required this.pendingWithdrawn,
    required this.approvalsInvalidated,
    required this.publishedRevisionsCreated,
  });
  final bool requiresConfirmation;
  final List<FeeCopyConflict> conflicts;
  final int draftUpdated;
  final int pendingWithdrawn;
  final int approvalsInvalidated;
  final int publishedRevisionsCreated;
  factory FeeCopyResult.fromJson(Map<String, dynamic> json) => FeeCopyResult(
    requiresConfirmation: json['requiresConfirmation'] == true,
    conflicts:
        (json['conflicts'] is List ? json['conflicts'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(FeeCopyConflict.fromJson)
            .toList(),
    draftUpdated: _intValue(json['draftUpdated']),
    pendingWithdrawn: _intValue(json['pendingWithdrawn']),
    approvalsInvalidated: _intValue(json['approvalsInvalidated']),
    publishedRevisionsCreated: _intValue(json['publishedRevisionsCreated']),
  );
}

class FeeWaiverSummary {
  const FeeWaiverSummary({
    required this.adjustmentId,
    required this.waiverType,
    required this.description,
    required this.amount,
    required this.status,
    required this.studentName,
    required this.customStudentId,
    required this.className,
    required this.feeName,
    required this.createdDate,
  });

  final int adjustmentId;
  final String waiverType;
  final String description;
  final double amount;
  final String status;
  final String studentName;
  final String customStudentId;
  final String className;
  final String feeName;
  final DateTime? createdDate;

  factory FeeWaiverSummary.fromJson(Map<String, dynamic> json) {
    return FeeWaiverSummary(
      adjustmentId: _intValue(json['adjustmentId']),
      waiverType: '${json['waiverType'] ?? 'Waiver'}',
      description: '${json['description'] ?? ''}',
      amount: _doubleValue(json['amount']),
      status: '${json['status'] ?? ''}',
      studentName: '${json['studentName'] ?? ''}',
      customStudentId: '${json['customStudentId'] ?? ''}',
      className: '${json['className'] ?? ''}',
      feeName: '${json['feeName'] ?? ''}',
      createdDate: _dateValue(json['createdDate']),
    );
  }
}

class FeeWaiverType {
  const FeeWaiverType({
    required this.id,
    required this.name,
    required this.description,
    required this.valueType,
    required this.defaultValue,
    required this.scope,
    required this.active,
    this.feeMasterItemIds = const [],
    this.adjustmentType = 'DISCOUNT',
  });

  final int id;
  final String name;
  final String description;
  final String valueType;
  final double defaultValue;
  final String scope;
  final bool active;
  final List<int> feeMasterItemIds;
  final String adjustmentType;

  bool get isPercentage => valueType == 'PERCENTAGE';
  bool get appliesToAllFees => scope == 'ALL_FEES';
  bool get isSurcharge => adjustmentType == 'SURCHARGE';
  String get adjustmentLabel => isSurcharge ? 'Surcharge' : 'Discount';

  factory FeeWaiverType.fromJson(Map<String, dynamic> json) => FeeWaiverType(
    id: _intValue(json['id']),
    name: '${json['name'] ?? ''}',
    description: '${json['description'] ?? ''}',
    valueType: '${json['valueType'] ?? ''}'.toUpperCase(),
    defaultValue: _doubleValue(json['defaultValue']),
    scope: '${json['scope'] ?? ''}'.toUpperCase(),
    active: json['active'] != false,
    adjustmentType: '${json['adjustmentType'] ?? 'DISCOUNT'}'.toUpperCase(),
    feeMasterItemIds: (json['feeMasterItemIds'] as List? ?? [])
        .map(_intValue)
        .toList(),
  );
}

class FeeWaiverAssessment {
  const FeeWaiverAssessment({
    required this.assessmentId,
    required this.feeName,
    required this.amount,
  });

  final int assessmentId;
  final String feeName;
  final double amount;

  factory FeeWaiverAssessment.fromJson(Map<String, dynamic> json) =>
      FeeWaiverAssessment(
        assessmentId: _intValue(json['assessmentId']),
        feeName: '${json['feeName'] ?? ''}',
        amount: _doubleValue(json['amount']),
      );
}

class FeeWaiverAssignment {
  const FeeWaiverAssignment({
    required this.id,
    required this.academicTermId,
    required this.customStudentId,
    required this.studentName,
    required this.className,
    required this.waiverTypeId,
    required this.waiverType,
    required this.valueType,
    required this.value,
    required this.scope,
    required this.eligibleAmount,
    required this.waivedAmount,
    required this.reason,
    required this.status,
    required this.assessments,
    required this.createdAt,
    this.createdById,
    this.applicationId,
    this.createdByName = '',
    this.assignedApproverId,
    this.assignedApproverName = '',
    this.supersedesWaiverId,
    this.changeType = 'NEW',
    this.changeReason = '',
    this.rejectionReason = '',
    this.submittedAt,
    this.reviewedAt,
    this.creatorOwned = false,
    this.canApprove = false,
    this.adjustmentType = 'DISCOUNT',
  });

  final int id;
  final int academicTermId;
  final String customStudentId;
  final String studentName;
  final String className;
  final int waiverTypeId;
  final String waiverType;
  final String valueType;
  final double value;
  final String scope;
  final double eligibleAmount;
  final double waivedAmount;
  final String reason;
  final String status;
  final List<FeeWaiverAssessment> assessments;
  final DateTime? createdAt;
  final int? createdById;
  final int? applicationId;
  final String createdByName;
  final int? assignedApproverId;
  final String assignedApproverName;
  final int? supersedesWaiverId;
  final String changeType;
  final String changeReason;
  final String rejectionReason;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;
  final bool creatorOwned;
  final bool canApprove;
  final String adjustmentType;

  bool get isDraft => status == 'DRAFT';
  bool get isPending => status == 'PENDING_APPROVAL';
  bool get isActive => status == 'ACTIVE';
  bool get isSurcharge => adjustmentType == 'SURCHARGE';
  double get adjustmentAmount => waivedAmount.abs();

  factory FeeWaiverAssignment.fromJson(Map<String, dynamic> json) =>
      FeeWaiverAssignment(
        id: _intValue(json['id']),
        academicTermId: _intValue(json['academicTermId']),
        customStudentId: '${json['customStudentId'] ?? ''}',
        studentName: '${json['studentName'] ?? ''}',
        className: '${json['className'] ?? ''}',
        waiverTypeId: _intValue(json['waiverTypeId']),
        waiverType: '${json['waiverType'] ?? ''}',
        valueType: '${json['valueType'] ?? ''}'.toUpperCase(),
        value: _doubleValue(json['value']),
        scope: '${json['scope'] ?? ''}'.toUpperCase(),
        eligibleAmount: _doubleValue(json['eligibleAmount']),
        waivedAmount: _doubleValue(json['waivedAmount']),
        adjustmentType: '${json['adjustmentType'] ?? 'DISCOUNT'}'.toUpperCase(),
        reason: '${json['reason'] ?? ''}',
        status: '${json['status'] ?? ''}'.toUpperCase(),
        assessments:
            (json['assessments'] is List
                    ? json['assessments'] as List
                    : const [])
                .whereType<Map<String, dynamic>>()
                .map(FeeWaiverAssessment.fromJson)
                .toList(),
        createdAt: _dateValue(json['createdAt']),
        applicationId: json['applicationId'] == null
            ? null
            : _intValue(json['applicationId']),
        createdById: json['createdById'] == null
            ? null
            : _intValue(json['createdById']),
        createdByName: '${json['createdByName'] ?? ''}',
        assignedApproverId: json['assignedApproverId'] == null
            ? null
            : _intValue(json['assignedApproverId']),
        assignedApproverName: '${json['assignedApproverName'] ?? ''}',
        supersedesWaiverId: json['supersedesWaiverId'] == null
            ? null
            : _intValue(json['supersedesWaiverId']),
        changeType: '${json['changeType'] ?? 'NEW'}'.toUpperCase(),
        changeReason: '${json['changeReason'] ?? ''}',
        rejectionReason: '${json['rejectionReason'] ?? ''}',
        submittedAt: _dateValue(json['submittedAt']),
        reviewedAt: _dateValue(json['reviewedAt']),
        creatorOwned: json['creatorOwned'] == true,
        canApprove: json['canApprove'] == true,
      );
}

class FeePaymentMethod {
  const FeePaymentMethod({
    required this.id,
    required this.method,
    required this.description,
  });

  final int id;
  final String method;
  final String description;

  factory FeePaymentMethod.fromJson(Map<String, dynamic> json) {
    return FeePaymentMethod(
      id: _intValue(json['id']),
      method: '${json['method'] ?? json['name'] ?? ''}',
      description: '${json['description'] ?? ''}',
    );
  }
}

bool canCollectFeesForRole(String? role) => canAccessPaymentsForRole(role);

// Matches PaymentController's role check, including its reversal endpoints.
bool canAccessPaymentsForRole(String? role) => const {
  'ADMIN',
  'ADMINISTRATOR',
  'HEAD_TEACHER',
  'HEADMASTER',
  'BURSAR',
}.contains(role?.trim().toUpperCase());

class HouseholdPaymentOptions {
  const HouseholdPaymentOptions({required this.termId, required this.students});
  final int termId;
  final List<HouseholdPaymentStudent> students;
  factory HouseholdPaymentOptions.fromJson(Map<String, dynamic> json) =>
      HouseholdPaymentOptions(
        termId: _feeInt(json['termId']),
        students: (json['students'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(HouseholdPaymentStudent.fromJson)
            .toList(),
      );
}

class HouseholdPaymentStudent {
  const HouseholdPaymentStudent({
    required this.customStudentId,
    required this.studentName,
    required this.balance,
    required this.items,
  });
  final String customStudentId;
  final String studentName;
  final double balance;
  final List<HouseholdPaymentItem> items;
  factory HouseholdPaymentStudent.fromJson(Map<String, dynamic> json) =>
      HouseholdPaymentStudent(
        customStudentId: '${json['customStudentId'] ?? ''}',
        studentName: '${json['studentName'] ?? ''}',
        balance: _feeDouble(json['balance']),
        items: (json['items'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(HouseholdPaymentItem.fromJson)
            .toList(),
      );
}

class HouseholdPaymentItem {
  const HouseholdPaymentItem({
    required this.assessmentId,
    required this.feeName,
    required this.categoryName,
    required this.outstandingAmount,
  });
  final int assessmentId;
  final String feeName;
  final String categoryName;
  final double outstandingAmount;
  factory HouseholdPaymentItem.fromJson(Map<String, dynamic> json) =>
      HouseholdPaymentItem(
        assessmentId: _feeInt(json['assessmentId']),
        feeName: '${json['feeName'] ?? ''}',
        categoryName: '${json['categoryName'] ?? ''}',
        outstandingAmount: _feeDouble(json['outstandingAmount']),
      );
}

class HouseholdPaymentResult {
  const HouseholdPaymentResult({required this.transactions});
  final List<HouseholdPaymentTransaction> transactions;
  factory HouseholdPaymentResult.fromJson(Map<String, dynamic> json) =>
      HouseholdPaymentResult(
        transactions: (json['transactions'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(HouseholdPaymentTransaction.fromJson)
            .toList(),
      );
}

class HouseholdPaymentTransaction {
  const HouseholdPaymentTransaction({
    required this.paymentId,
    required this.transactionNumber,
    required this.receiptNumber,
    required this.studentName,
    required this.amount,
    required this.status,
    required this.allocations,
  });
  final int paymentId;
  final String transactionNumber;
  final String receiptNumber;
  final String studentName;
  final double amount;
  final String status;
  final List<HouseholdPaymentAllocation> allocations;
  factory HouseholdPaymentTransaction.fromJson(Map<String, dynamic> json) =>
      HouseholdPaymentTransaction(
        paymentId: _feeInt(json['paymentId']),
        transactionNumber: '${json['transactionNumber'] ?? ''}',
        receiptNumber: '${json['receiptNumber'] ?? ''}',
        studentName: '${json['studentName'] ?? ''}',
        amount: _feeDouble(json['amount']),
        status: '${json['status'] ?? ''}',
        allocations: (json['allocations'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(HouseholdPaymentAllocation.fromJson)
            .toList(),
      );
}

class HouseholdPaymentAllocation {
  const HouseholdPaymentAllocation({
    required this.assessmentId,
    required this.feeName,
    required this.amount,
  });
  final int assessmentId;
  final String feeName;
  final double amount;
  factory HouseholdPaymentAllocation.fromJson(Map<String, dynamic> json) =>
      HouseholdPaymentAllocation(
        assessmentId: _feeInt(json['assessmentId']),
        feeName: '${json['feeName'] ?? ''}',
        amount: _feeDouble(json['amount']),
      );
}

int _feeInt(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
double _feeDouble(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

class FeePaymentRequest {
  const FeePaymentRequest({
    required this.assessmentId,
    required this.customStudentId,
    required this.customSchoolId,
    required this.payerName,
    required this.amount,
    required this.paymentDate,
    required this.paymentMethodId,
    required this.referenceNumber,
    required this.receivedBy,
    required this.description,
    required this.termId,
    required this.physicalReceiptNumber,
    this.receiptPhotoBytes,
    this.receiptPhotoFileName,
    this.chequeNumber,
    this.chequeBank,
    this.chequeDate,
    this.overpaymentConfirmed = false,
    this.overpaymentReason,
    required this.idempotencyKey,
  });

  final String customStudentId;
  final int assessmentId;
  final String customSchoolId;
  final String payerName;
  final double amount;
  final DateTime paymentDate;
  final int paymentMethodId;
  final String referenceNumber;
  final String receivedBy;
  final String description;
  final int termId;
  final String physicalReceiptNumber;
  final List<int>? receiptPhotoBytes;
  final String? receiptPhotoFileName;
  final String? chequeNumber;
  final String? chequeBank;
  final DateTime? chequeDate;
  final bool overpaymentConfirmed;
  final String? overpaymentReason;
  final String idempotencyKey;
}

class FeePaymentReceipt {
  const FeePaymentReceipt({
    required this.paymentId,
    required this.receiptNumber,
    required this.studentName,
    required this.amount,
    required this.paymentMethod,
    required this.paymentDate,
    required this.status,
    required this.balance,
    required this.creditBalance,
    required this.overpaymentAmount,
    this.overpaymentReason,
  });

  final int paymentId;
  final String receiptNumber;
  final String studentName;
  final double amount;
  final String paymentMethod;
  final DateTime? paymentDate;
  final String status;
  final double balance;
  final double creditBalance;
  final double overpaymentAmount;
  final String? overpaymentReason;

  factory FeePaymentReceipt.fromJson(Map<String, dynamic> json) {
    return FeePaymentReceipt(
      paymentId: _intValue(json['paymentId']),
      receiptNumber:
          '${json['receiptNumber'] ?? json['paymentReference'] ?? ''}',
      studentName: '${json['studentName'] ?? ''}',
      amount: _doubleValue(json['amountPaid'] ?? json['amount']),
      paymentMethod: '${json['paymentMethod'] ?? ''}',
      paymentDate: _dateValue(json['receiptDate'] ?? json['paymentDate']),
      status: '${json['status'] ?? ''}'.toUpperCase(),
      balance: _doubleValue(json['balance']),
      creditBalance: _doubleValue(json['creditBalance']),
      overpaymentAmount: _doubleValue(json['overpaymentAmount']),
      overpaymentReason: json['overpaymentReason']?.toString(),
    );
  }
}

class FeeStudentAccount {
  const FeeStudentAccount({
    required this.termId,
    required this.termName,
    required this.academicYear,
    required this.customStudentId,
    required this.studentName,
    required this.className,
    required this.totalFees,
    required this.totalAdjustments,
    required this.totalExpected,
    required this.totalPaid,
    required this.balance,
    required this.paymentStatus,
    required this.assessments,
    required this.adjustments,
    required this.payments,
  });

  final int termId;
  final String termName;
  final String academicYear;
  final String customStudentId;
  final String studentName;
  final String className;
  final double totalFees;
  final double totalAdjustments;
  final double totalExpected;
  final double totalPaid;
  final double balance;
  final String paymentStatus;
  final List<FeeAssessmentLine> assessments;
  final List<FeeAccountAdjustment> adjustments;
  final List<FeeStudentPayment> payments;

  factory FeeStudentAccount.fromJson(Map<String, dynamic> json) {
    return FeeStudentAccount(
      termId: _intValue(json['termId']),
      termName: '${json['termName'] ?? ''}',
      academicYear: '${json['academicYear'] ?? ''}',
      customStudentId: '${json['customStudentId'] ?? ''}',
      studentName: '${json['studentName'] ?? ''}',
      className: '${json['className'] ?? ''}',
      totalFees: _doubleValue(json['totalFees']),
      totalAdjustments: _doubleValue(json['totalAdjustments']),
      totalExpected: _doubleValue(json['totalExpected']),
      totalPaid: _doubleValue(json['totalPaid']),
      balance: _doubleValue(json['balance']),
      paymentStatus: '${json['paymentStatus'] ?? ''}',
      assessments:
          (json['assessments'] is List ? json['assessments'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(FeeAssessmentLine.fromJson)
              .toList(),
      adjustments:
          (json['adjustments'] is List ? json['adjustments'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(FeeAccountAdjustment.fromJson)
              .toList(),
      payments: (json['payments'] is List ? json['payments'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(FeeStudentPayment.fromJson)
          .toList(),
    );
  }
}

class FeeAssessmentLine {
  const FeeAssessmentLine({
    required this.assessmentId,
    this.feeMasterItemId = 0,
    required this.itemKey,
    required this.feeName,
    required this.categoryName,
    required this.description,
    required this.amount,
    this.adjustedAmount,
    required this.dueDate,
    required this.status,
  });

  final int assessmentId, feeMasterItemId;
  final String itemKey;
  final String feeName;
  final String categoryName;
  final String description;
  final double amount;
  final double? adjustedAmount;
  final DateTime? dueDate;
  final String status;

  factory FeeAssessmentLine.fromJson(Map<String, dynamic> json) {
    return FeeAssessmentLine(
      assessmentId: _intValue(json['assessmentId']),
      feeMasterItemId: _intValue(json['feeMasterItemId']),
      itemKey: '${json['itemKey'] ?? ''}',
      feeName: '${json['feeName'] ?? 'Fee item'}',
      categoryName: '${json['categoryName'] ?? ''}',
      description: '${json['description'] ?? ''}',
      amount: _doubleValue(json['amount']),
      adjustedAmount: json['adjustedAmount'] == null
          ? null
          : _doubleValue(json['adjustedAmount']),
      dueDate: _dateValue(json['dueDate']),
      status: '${json['status'] ?? ''}',
    );
  }
}

class FeeAccountAdjustment {
  const FeeAccountAdjustment({
    required this.adjustmentId,
    this.publicId = '',
    required this.adjustmentType,
    required this.feeName,
    required this.description,
    required this.amount,
    required this.status,
    required this.createdDate,
    this.assessmentAmounts = const {},
  });

  final int adjustmentId;
  final String publicId;
  final String adjustmentType;
  final String feeName;
  final String description;
  final double amount;
  final String status;
  final DateTime? createdDate;
  final Map<int, double> assessmentAmounts;

  bool get isTemplateAdjustment {
    final type = adjustmentType.trim().toUpperCase();
    return type.startsWith('WAIVER:') || type.startsWith('GROUP SURCHARGE:');
  }

  factory FeeAccountAdjustment.fromJson(Map<String, dynamic> json) {
    return FeeAccountAdjustment(
      adjustmentId: _intValue(json['adjustmentId']),
      publicId: '${json['publicId'] ?? ''}',
      adjustmentType: '${json['adjustmentType'] ?? 'Adjustment'}',
      feeName: '${json['feeName'] ?? ''}',
      description: '${json['description'] ?? ''}',
      amount: _doubleValue(json['amount']),
      status: '${json['status'] ?? ''}',
      createdDate: _dateValue(json['createdDate']),
      assessmentAmounts: {
        if (json['assessmentAmounts'] is Map)
          for (final entry in (json['assessmentAmounts'] as Map).entries)
            _intValue(entry.key): _doubleValue(entry.value),
      },
    );
  }
}

class FeePaymentAllocation {
  const FeePaymentAllocation({
    required this.assessmentId,
    required this.amount,
    required this.appliedAmount,
  });

  final int assessmentId;
  final double amount;
  final double appliedAmount;
}

class FeeStudentPayment {
  const FeeStudentPayment({
    required this.id,
    required this.amount,
    required this.refundedAmount,
    required this.netAmount,
    required this.paymentDate,
    required this.paymentMethod,
    required this.referenceNumber,
    this.receiptNumber = '',
    required this.receivedBy,
    required this.termId,
    required this.status,
    required this.statusReason,
    required this.chequeNumber,
    required this.chequeBank,
    required this.chequeDate,
    required this.overpaymentAmount,
    required this.overpaymentReason,
    this.allocations = const [],
  });

  final int id;
  final double amount;
  final double refundedAmount;
  final double netAmount;
  final DateTime? paymentDate;
  final String paymentMethod;
  final String referenceNumber;
  final String receiptNumber;
  String get displayReference =>
      receiptNumber.isEmpty ? referenceNumber : receiptNumber;
  final String receivedBy;
  final int termId;
  final String status;
  final String statusReason;
  final String chequeNumber;
  final String chequeBank;
  final DateTime? chequeDate;
  final double overpaymentAmount;
  final String overpaymentReason;
  final List<FeePaymentAllocation> allocations;

  factory FeeStudentPayment.fromJson(Map<String, dynamic> json) {
    return FeeStudentPayment(
      id: _intValue(json['id'] ?? json['paymentId']),
      amount: _doubleValue(json['amount']),
      refundedAmount: _doubleValue(json['refundedAmount']),
      netAmount: _doubleValue(json['netAmount'] ?? json['amount']),
      paymentDate: _dateValue(json['paymentDate']),
      paymentMethod:
          '${json['paymentMethodName'] ?? json['paymentMethod'] ?? ''}',
      referenceNumber: '${json['referenceNumber'] ?? ''}',
      receiptNumber: '${json['receiptNumber'] ?? ''}',
      receivedBy: '${json['receivedBy'] ?? ''}',
      termId: _intValue(json['termId']),
      status: '${json['status'] ?? ''}',
      statusReason: '${json['statusReason'] ?? ''}',
      chequeNumber: '${json['chequeNumber'] ?? ''}',
      chequeBank: '${json['chequeBank'] ?? ''}',
      chequeDate: _dateValue(json['chequeDate']),
      overpaymentAmount: _doubleValue(json['overpaymentAmount']),
      overpaymentReason: '${json['overpaymentReason'] ?? ''}',
      allocations: (json['allocations'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(
            (line) => FeePaymentAllocation(
              assessmentId: _intValue(line['assessmentId']),
              amount: _doubleValue(line['amount']),
              appliedAmount: _doubleValue(line['appliedAmount']),
            ),
          )
          .toList(growable: false),
    );
  }
}

class PaymentReversal {
  const PaymentReversal({
    required this.id,
    required this.paymentId,
    required this.paymentReference,
    this.receiptNumber = '',
    required this.customStudentId,
    required this.studentName,
    required this.termId,
    required this.amount,
    required this.status,
    required this.reason,
    required this.requestedBy,
    required this.requesterName,
    required this.approverId,
    required this.approverName,
    required this.decisionReason,
    required this.decidedByName,
    required this.reversalReference,
    required this.createdAt,
    required this.decidedAt,
  });

  final int id;
  final int paymentId;
  final String paymentReference;
  final String receiptNumber;
  final String customStudentId;
  final String studentName;
  final int termId;
  final double amount;
  final String status;
  final String reason;
  final String requestedBy;
  final String requesterName;
  final int approverId;
  final String approverName;
  final String decisionReason;
  final String decidedByName;
  final String reversalReference;
  final DateTime? createdAt;
  final DateTime? decidedAt;

  bool get isActive => status == 'DRAFT' || status == 'PENDING_APPROVAL';

  factory PaymentReversal.fromJson(Map<String, dynamic> json) =>
      PaymentReversal(
        id: _intValue(json['id']),
        paymentId: _intValue(json['paymentId']),
        paymentReference: '${json['paymentReference'] ?? ''}',
        receiptNumber: '${json['receiptNumber'] ?? ''}'.trim(),
        customStudentId: '${json['customStudentId'] ?? ''}',
        studentName: '${json['studentName'] ?? ''}',
        termId: _intValue(json['termId']),
        amount: _doubleValue(json['amount']),
        status: '${json['status'] ?? ''}'.toUpperCase(),
        reason: '${json['reason'] ?? ''}',
        requestedBy: '${json['requestedBy'] ?? ''}',
        requesterName: '${json['requesterName'] ?? ''}',
        approverId: _intValue(json['approverId']),
        approverName: '${json['approverName'] ?? ''}',
        decisionReason: '${json['decisionReason'] ?? ''}',
        decidedByName: '${json['decidedByName'] ?? ''}',
        reversalReference: '${json['reversalReference'] ?? ''}',
        createdAt: _dateValue(json['createdAt']),
        decidedAt: _dateValue(json['decidedAt']),
      );
}

String _dateOnly(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

DateTime? _dateValue(Object? value) {
  if (value is DateTime) return value;
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim());
  }
  if (value is List && value.length >= 3) {
    final year = _intValue(value[0]);
    final month = _intValue(value[1]);
    final day = _intValue(value[2]);
    if (year > 0 && month > 0 && day > 0) {
      final hour = value.length > 3 ? _intValue(value[3]) : 0;
      final minute = value.length > 4 ? _intValue(value[4]) : 0;
      final second = value.length > 5 ? _intValue(value[5]) : 0;
      return DateTime(year, month, day, hour, minute, second);
    }
  }
  return null;
}

String _approvalTimestamp(Object? value) {
  if (value is String) return value.trim();
  if (value is! List ||
      value.length < 5 ||
      value.length > 7 ||
      value.any((part) => part is! int)) {
    return '';
  }

  // Preserve the nanoseconds from a Java LocalDateTime array for exact comparison.
  String part(int index, [int width = 2]) =>
      (index < value.length ? value[index] : 0).toString().padLeft(width, '0');
  final fraction = value.length == 7 ? '.${part(6, 9)}' : '';
  return '${part(0, 4)}-${part(1)}-${part(2)}'
      'T${part(3)}:${part(4)}:${part(5)}$fraction';
}

int _intValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

double _doubleValue(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? 0;
  return 0;
}
