import '../../attendance/domain/attendance_change_history.dart';
import '../../fees/domain/fee_models.dart';
import '../../fees/domain/class_requirement_models.dart';

enum EnrolledStudentStatus { active, inactive, transferred }

enum StudentTransferType { sameGradeDifferentStream, differentGrade }

class StudentTransferApprover {
  const StudentTransferApprover({
    required this.id,
    required this.name,
    required this.role,
  });
  final int id;
  final String name, role;
  String get label => '$name · $role';
}

class StudentPlacement {
  const StudentPlacement({
    required this.placementId,
    required this.gradeLevelId,
    required this.gradeName,
    required this.streamId,
    required this.streamName,
    required this.effectiveFrom,
    this.effectiveTo,
    required this.active,
    this.termStart,
    this.termEnd,
    this.reason = '',
  });
  final int placementId, gradeLevelId, streamId;
  final String gradeName, streamName, reason;
  final DateTime effectiveFrom;
  final DateTime? effectiveTo, termStart, termEnd;
  final bool active;
  String get label => '$gradeName — $streamName';
}

class StudentTransferDestination {
  const StudentTransferDestination({
    required this.gradeLevelId,
    required this.gradeName,
    required this.streamId,
    required this.streamName,
    this.feeReady = true,
  });
  final int gradeLevelId, streamId;
  final String gradeName, streamName;
  final bool feeReady;
  String get label => '$gradeName — $streamName';
}

class StudentTransferInput {
  const StudentTransferInput({
    required this.type,
    required this.destinationGradeLevelId,
    required this.destinationStreamId,
    required this.effectiveDate,
    required this.reason,
    this.previewToken,
    this.actorUserId,
    this.approverId,
  });
  final StudentTransferType type;
  final int destinationGradeLevelId, destinationStreamId;
  final DateTime effectiveDate;
  final String reason;
  final String? previewToken;
  final int? actorUserId;
  final int? approverId;
}

class StudentTransferOutcome {
  const StudentTransferOutcome({
    required this.placement,
    required this.pendingApproval,
    this.message = '',
  });
  final StudentPlacement placement;
  final bool pendingApproval;
  final String message;
}

class StudentTransferPreview {
  const StudentTransferPreview({
    required this.previewToken,
    required this.source,
    required this.destination,
    required this.effectiveDate,
    required this.reason,
    required this.gradeChanged,
    required this.feeMessage,
    required this.attendanceMessage,
  });
  final String previewToken, reason, feeMessage, attendanceMessage;
  final StudentPlacement source;
  final StudentTransferDestination destination;
  final DateTime effectiveDate;
  final bool gradeChanged;
}

class EnrolledStudent {
  const EnrolledStudent({
    required this.id,
    required this.name,
    required this.className,
    required this.gender,
    required this.dateOfBirth,
    required this.guardianName,
    required this.guardianRelationship,
    required this.guardianPhone,
    required this.householdId,
    this.householdRecordId,
    required this.status,
    required this.enrolledOn,
    required this.newThisTerm,
    required this.attendanceRate,
    required this.feeBalance,
    required this.requirementsCompleted,
    required this.requirementsTotal,
    required this.countryOfBirth,
    required this.cityOfBirth,
    required this.religion,
    required this.address,
    required this.bloodGroup,
    required this.medicalAlerts,
    required this.medicalConditions,
    required this.allergies,
    required this.vaccinations,
    required this.householdMembers,
    required this.attendance,
    required this.fees,
    required this.feeAdjustments,
    required this.payments,
    this.paymentReversals = const [],
    required this.requirements,
    required this.documents,
    required this.activity,
    this.feeTermId = 0,
  });

  final String id;
  final String name;
  final String className;
  final String gender;
  final DateTime dateOfBirth;
  final String guardianName;
  final String guardianRelationship;
  final String guardianPhone;
  final String householdId;
  final int? householdRecordId;
  final EnrolledStudentStatus status;
  final DateTime? enrolledOn;
  final bool newThisTerm;
  final double attendanceRate;
  final double feeBalance;
  final int requirementsCompleted;
  final int requirementsTotal;
  final String countryOfBirth;
  final String cityOfBirth;
  final String religion;
  final String address;
  final String bloodGroup;
  final List<String> medicalAlerts;
  final List<StudentMedicalCondition> medicalConditions;
  final StudentAllergies allergies;
  final List<StudentVaccination> vaccinations;
  final List<StudentHouseholdMember> householdMembers;
  final List<StudentAttendanceEntry> attendance;
  final List<StudentFeeItem> fees;
  final List<StudentFeeAdjustment> feeAdjustments;
  final List<StudentPayment> payments;
  final List<StudentPaymentReversal> paymentReversals;
  final List<StudentRequirement> requirements;
  final List<StudentDocument> documents;
  final List<StudentActivity> activity;
  final int feeTermId;

  int get requirementsOutstanding => requirements
      .where(
        (item) =>
            item.status == StudentRequirementStatus.outstanding ||
            item.status == StudentRequirementStatus.partial,
      )
      .length;

  int get requirementsAwaitingPublication => requirements
      .where(
        (item) =>
            !item.studentSpecific &&
            item.status == StudentRequirementStatus.awaitingPublication,
      )
      .length;

  int get requirementsPendingActivation => requirements
      .where(
        (item) => item.status == StudentRequirementStatus.awaitingPublication,
      )
      .length;

  int get activeRequirementsTotal =>
      (requirementsTotal -
              requirementsPendingActivation -
              requirements
                  .where(
                    (item) => item.status == StudentRequirementStatus.inactive,
                  )
                  .length)
          .clamp(0, requirementsTotal);
}

class StudentMedicalCondition {
  const StudentMedicalCondition({
    required this.name,
    required this.hasCondition,
    this.conditionTypeId,
    this.notes = '',
  });

  final String name;
  final bool? hasCondition;
  final int? conditionTypeId;
  final String notes;
}

class StudentAllergies {
  const StudentAllergies({
    this.food = const [],
    this.medication = const [],
    this.environmental = const [],
  });

  final List<String> food;
  final List<String> medication;
  final List<String> environmental;
}

enum StudentVaccinationStatus { received, pending, notReceived, unanswered }

class StudentVaccination {
  const StudentVaccination({
    this.id,
    required this.name,
    required this.status,
    required this.required,
    this.receivedOn,
    this.notes = '',
  });

  final int? id;
  final String name;
  final StudentVaccinationStatus status;
  final bool required;
  final DateTime? receivedOn;
  final String notes;
}

enum StudentHouseholdMemberType { guardian, student }

class StudentHouseholdMember {
  const StudentHouseholdMember({
    required this.id,
    required this.name,
    required this.relationship,
    required this.type,
    this.subtitle = '',
    this.primary = false,
  });

  final String id;
  final String name;
  final String relationship;
  final StudentHouseholdMemberType type;
  final String subtitle;
  final bool primary;
}

class StudentAttendanceEntry {
  const StudentAttendanceEntry({
    required this.date,
    required this.status,
    this.streamId,
    this.note = '',
  });

  final int? streamId;
  final DateTime date;
  final String status;
  final String note;
}

class StudentFeeItem {
  const StudentFeeItem({
    this.id = 0,
    required this.name,
    required this.amount,
    required this.paid,
    this.category = '',
    this.description = '',
    this.dueDate,
  });
  final int id;

  final String name;
  final double amount;
  final double paid;
  final String category;
  final String description;
  final DateTime? dueDate;

  double get balance => amount - paid;
}

enum StudentFeeAdjustmentType { discount, surcharge }

enum StudentFeeAdjustmentStatus {
  draft,
  pending,
  changesRequested,
  approved,
  complete,
  rejected,
  reversed,
  cancelled,
}

class StudentFeeAdjustment {
  const StudentFeeAdjustment({
    required this.id,
    this.publicId = '',
    required this.feeName,
    required this.type,
    required this.amount,
    required this.description,
    required this.status,
    required this.createdOn,
    required this.createdBy,
    this.assignedApproverId = 0,
    this.assignedApproverName = '',
  });

  final String id;
  final String publicId;
  String get displayReference => publicId.isEmpty ? id : publicId;
  final String feeName;
  final StudentFeeAdjustmentType type;
  final double amount;
  final String description;
  final StudentFeeAdjustmentStatus status;
  final DateTime createdOn;
  final String createdBy;
  final int assignedApproverId;
  final String assignedApproverName;

  bool get affectsBalance =>
      status == StudentFeeAdjustmentStatus.approved ||
      status == StudentFeeAdjustmentStatus.complete ||
      status == StudentFeeAdjustmentStatus.reversed;

  double get signedAmount =>
      type == StudentFeeAdjustmentType.discount ? -amount.abs() : amount.abs();

  StudentFeeAdjustment copyWith({
    String? id,
    String? feeName,
    StudentFeeAdjustmentType? type,
    double? amount,
    String? description,
    StudentFeeAdjustmentStatus? status,
    DateTime? createdOn,
    String? createdBy,
    int? assignedApproverId,
    String? assignedApproverName,
  }) {
    return StudentFeeAdjustment(
      id: id ?? this.id,
      publicId: publicId,
      feeName: feeName ?? this.feeName,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      description: description ?? this.description,
      status: status ?? this.status,
      createdOn: createdOn ?? this.createdOn,
      createdBy: createdBy ?? this.createdBy,
      assignedApproverId: assignedApproverId ?? this.assignedApproverId,
      assignedApproverName: assignedApproverName ?? this.assignedApproverName,
    );
  }
}

class StudentPayment {
  const StudentPayment({
    this.id = 0,
    required this.date,
    required this.amount,
    required this.method,
    required this.receiptNumber,
    this.recordedAmount = 0,
    this.refundedAmount = 0,
    this.status = '',
    this.statusReason = '',
    this.receivedBy = '',
    this.overpaymentAmount = 0,
    this.overpaymentReason = '',
    this.allocations = const [],
  });

  final int id;
  final DateTime date;

  /// Amount currently applied to the student's balance.
  final double amount;
  final String method;
  final String receiptNumber;

  /// Amount originally collected before any reversal.
  final double recordedAmount;
  final double refundedAmount;
  final String status;
  final String statusReason;
  final String receivedBy;
  final double overpaymentAmount;
  final String overpaymentReason;
  final List<FeePaymentAllocation> allocations;

  bool get hasOfficialReceipt =>
      id > 0 && const {'COMPLETED', 'PARTIALLY_REFUNDED'}.contains(status.toUpperCase());

  bool get isReversed => status.toUpperCase() == 'REVERSED';
  bool get isPending => status.toUpperCase() == 'PENDING';
  bool get isEligibleForReversal =>
      id > 0 && status.trim().toUpperCase() == 'COMPLETED';
}

class StudentPaymentReversal {
  const StudentPaymentReversal({
    required this.id,
    required this.paymentId,
    required this.paymentReference,
    this.receiptNumber = '',
    required this.amount,
    required this.status,
    required this.reason,
    required this.requesterName,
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
  final double amount;
  final String status;
  final String reason;
  final String requesterName;
  final String approverName;
  final String decisionReason;
  final String decidedByName;
  final String reversalReference;
  final DateTime? createdAt;
  final DateTime? decidedAt;

  bool get isActive =>
      const {'DRAFT', 'PENDING_APPROVAL'}.contains(status.toUpperCase());
}

enum StudentRequirementStatus {
  complete,
  partial,
  outstanding,
  waived,
  awaitingPublication,
  inactive,
}

enum StudentItemExemptionStatus {
  draft,
  pendingApproval,
  changesRequested,
  approved,
}

class StudentRequirement {
  const StudentRequirement({
    required this.id,
    required this.name,
    required this.requiredQuantity,
    required this.receivedQuantity,
    required this.unit,
    required this.status,
    this.note = '',
    this.isFromPreviousTerm = false,
    this.sourceTerm = '',
    this.studentSpecific = false,
    this.customRequirement,
    this.exemptionRequestId = 0,
    this.exemptionStatus,
    this.exemptionApproverName = '',
    this.exemptionRejectionReason = '',
    this.adjustment,
    this.quantityAdjusted = false,
  });

  final String id;
  final String name;
  final int requiredQuantity;
  final int receivedQuantity;
  final String unit;
  final StudentRequirementStatus status;
  final String note;
  final bool isFromPreviousTerm;
  final String sourceTerm;
  final bool studentSpecific;
  final StudentCustomRequirement? customRequirement;
  final int exemptionRequestId;
  final StudentItemExemptionStatus? exemptionStatus;
  final String exemptionApproverName;
  final String exemptionRejectionReason;
  final StudentRequirementAdjustment? adjustment;
  final bool quantityAdjusted;

  StudentRequirementAdjustment? get quantityAdjustment =>
      switch (adjustment?.type) {
        RequirementAdjustmentType.increasedQuantity ||
        RequirementAdjustmentType.reducedQuantity ||
        RequirementAdjustmentType.partialWaiver => adjustment,
        _ => null,
      };

  bool get hasAdjustmentHistory => adjustment != null || quantityAdjusted;

  bool get hasAppliedAdjustment =>
      quantityAdjusted ||
      (adjustment != null &&
          (adjustment!.workflowStatus == null ||
              adjustment!.workflowStatus ==
                  StudentSpecificRequirementStatus.active));

  bool get hasPendingExemption =>
      exemptionStatus == StudentItemExemptionStatus.pendingApproval;

  bool get hasPendingItemChange =>
      hasPendingExemption ||
      quantityAdjustment?.workflowStatus ==
          StudentSpecificRequirementStatus.pendingApproval;
}

class StudentItemCollectionEntry {
  const StudentItemCollectionEntry({
    required this.requirementId,
    required this.quantityReceived,
  });

  final String requirementId;
  final int quantityReceived;
}

class StudentItemCollectionReceiptLine {
  const StudentItemCollectionReceiptLine({
    required this.requirementId,
    required this.itemName,
    required this.unit,
    required this.quantityReceived,
    required this.totalReceived,
    required this.requiredQuantity,
  });

  final String requirementId;
  final String itemName;
  final String unit;
  final int quantityReceived;
  final int totalReceived;
  final int requiredQuantity;
}

class StudentItemCollectionReceipt {
  const StudentItemCollectionReceipt({
    required this.id,
    required this.number,
    required this.studentId,
    required this.studentName,
    required this.className,
    required this.academicTerm,
    required this.collectedAt,
    required this.collectedBy,
    required this.lines,
    this.notes = '',
  });

  final int id;
  final String number;
  final String studentId;
  final String studentName;
  final String className;
  final String academicTerm;
  final DateTime collectedAt;
  final String collectedBy;
  final List<StudentItemCollectionReceiptLine> lines;
  final String notes;

  int get totalQuantityCollected =>
      lines.fold(0, (total, line) => total + line.quantityReceived);
}

class StudentDocument {
  const StudentDocument({
    required this.name,
    required this.fileName,
    required this.status,
    required this.updatedOn,
  });

  final String name;
  final String fileName;
  final String status;
  final DateTime? updatedOn;
}

class StudentActivity {
  const StudentActivity({
    required this.title,
    required this.description,
    required this.occurredOn,
  });

  final String title;
  final String description;
  final DateTime occurredOn;
}

class FormerStudent {
  const FormerStudent({
    required this.status,
    this.leftOn,
    this.balance = 0,
    this.canPay = false,
    required this.id,
    required this.name,
    required this.grade,
    required this.term,
    required this.year,
  });

  final String id;
  final String name;
  final String grade;
  final String term;
  final String year;
  final String status;
  final DateTime? leftOn;
  final double balance;
  final bool canPay;
}

enum StudentRegisterView { assessed, admitted, browse }

class StudentRegisterEntry {
  const StudentRegisterEntry({
    required this.id,
    required this.name,
    required this.grade,
    required this.section,
    required this.status,
    required this.subject,
    this.assessedAt,
    this.admittedAt,
  });

  final String id;
  final String name;
  final String grade;
  final String section;
  final String status;
  final String subject;
  final DateTime? assessedAt;
  final DateTime? admittedAt;

  bool get former => status == 'ALUMNI' || status == 'WITHDRAWN';
  String get className => section.isEmpty || section.startsWith(grade)
      ? (section.isEmpty ? grade : section)
      : '$grade · $section';
}

class StudentRegisterPage {
  const StudentRegisterPage({
    required this.students,
    required this.grades,
    required this.hasNext,
  });

  final List<StudentRegisterEntry> students;
  final List<String> grades;
  final bool hasNext;
}

abstract interface class StudentRegisterRepository {
  Future<StudentRegisterPage> getRegister({
    required StudentRegisterView view,
    required String search,
    required String grade,
    required int page,
  });
  Future<FormerStudent> getFormerStudent(String studentId);
}

abstract interface class StudentAcademicHistoryRepository {
  bool get canViewAcademicHistory;
  Future<List<Map<String, dynamic>>> academicPeriods(String studentId);
  Future<Map<String, dynamic>> academicHistory(String studentId, int term);
  Future<List<int>> academicReport(String studentId, int term, int? version);
}

abstract interface class StudentAttendanceHistoryRepository {
  Future<List<AttendanceChangeHistoryEntry>> attendanceChanges(
    String studentId, int streamId, DateTime day,
  );
  Future<List<StudentAttendanceEntry>> attendanceHistory(
    String studentId, DateTime from, DateTime to,
  );
}

abstract interface class StudentsRepository {
  Future<List<FormerStudent>> getFormerStudents();
  Future<List<int>> getFinalReport(String studentId);

  Future<List<EnrolledStudent>> getEnrolledStudents();

  Future<EnrolledStudent> getStudent(String studentId);

  Future<StudentItemCollectionReceipt> collectStudentItems({
    required String studentId,
    required String idempotencyKey,
    required List<StudentItemCollectionEntry> items,
    String notes = '',
  });

  Future<List<int>> downloadFeePaymentReceipt(int paymentId);

  Future<PaymentReversal> createPaymentReversal({
    required int paymentId,
    required String reason,
    int? approverId,
    required bool submitForApproval,
  });

  Future<List<int>> downloadStudentItemReceipt({
    required String studentId,
    required int receiptId,
  });

  Future<List<StudentItemCollectionReceipt>> getStudentItemReceipts({
    required String studentId,
  });

  Future<List<int>> downloadStudentItemReceipts({
    required String studentId,
    required List<int> receiptIds,
  });

  Future<List<FeeAdjustmentApprover>> getItemExemptionApprovers({
    required String studentId,
  });

  Future<List<StudentRequirementAdjustment>> getItemAdjustmentHistory({
    required String studentId,
    required String requirementId,
  });

  Future<void> saveStudentRequirement({
    required StudentCustomRequirement requirement,
    required int academicTermId,
    required bool editing,
  });

  Future<List<FeeApprover>> getStudentRequirementApprovers();

  Future<void> submitStudentRequirement(
    String requirementId,
    int approverId, {
    String note = '',
  });

  Future<void> withdrawStudentRequirement(String requirementId);

  Future<void> approveStudentRequirement(String requirementId);

  Future<void> rejectStudentRequirement(String requirementId, String reason);

  Future<void> deleteStudentRequirement(String requirementId);

  Future<void> exemptStudentFromItem({
    required String studentId,
    required String requirementId,
    required String reason,
    int? approverId,
    required bool submit,
  });

  Future<void> adjustStudentItemQuantity({
    required String studentId,
    required String requirementId,
    required int adjustedQuantity,
    required String reason,
    int? approverId,
    required bool submit,
  });

  Future<List<FeeAdjustmentApprover>> getFeeAdjustmentApprovers();

  Future<StudentFeeAdjustment> createFeeAdjustment({
    required String customStudentId,
    required int termId,
    required int feeId,
    required StudentFeeAdjustmentType type,
    required double amount,
    required String description,
    required StudentFeeAdjustmentStatus status,
    int? approverId,
  });

  Future<StudentFeeAdjustment> updateFeeAdjustment({
    required StudentFeeAdjustment adjustment,
    required int feeId,
    required double amount,
    required String description,
    String? changeReason,
    int? approverId,
  });

  Future<StudentFeeAdjustment> cancelFeeAdjustment({
    required StudentFeeAdjustment adjustment,
    required String reason,
  });

  Future<StudentPlacement> getCurrentPlacement(String studentId);
  Future<List<StudentPlacement>> getPlacementHistory(String studentId);
  Future<List<StudentTransferDestination>> getTransferDestinations(
    String studentId,
  );
  Future<List<StudentTransferApprover>> getTransferApprovers(String studentId);
  Future<StudentTransferPreview> previewTransfer(
    String studentId,
    StudentTransferInput input,
  );
  Future<StudentTransferOutcome> confirmTransfer(
    String studentId,
    StudentTransferInput input,
  );
}
