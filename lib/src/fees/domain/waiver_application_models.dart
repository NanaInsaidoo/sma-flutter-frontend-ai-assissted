class WaiverApplicationDraft {
  const WaiverApplicationDraft({
    required this.academicTermId,
    required this.templateId,
    required this.targetScope,
    required this.feeScope,
    required this.valueType,
    required this.value,
    required this.reason,
    this.gradeKey,
    this.sectionIds = const [],
    this.feeMasterItemIds = const [],
    this.previousApplicationId,
    this.revoke = false,
  });

  final int academicTermId, templateId;
  final String targetScope, feeScope, valueType, reason;
  final double value;
  final String? gradeKey;
  final List<int> sectionIds, feeMasterItemIds;
  final int? previousApplicationId;
  final bool revoke;

  Map<String, dynamic> toJson() => {
    'academicTermId': academicTermId,
    'templateId': templateId,
    'targetScope': targetScope,
    'gradeKey': gradeKey,
    'sectionIds': sectionIds,
    'feeScope': feeScope,
    'feeMasterItemIds': feeMasterItemIds,
    'valueType': valueType,
    'value': value,
    'reason': reason,
    'previousApplicationId': previousApplicationId,
    'revoke': revoke,
  };

  factory WaiverApplicationDraft.fromJson(Map<String, dynamic> json) =>
      WaiverApplicationDraft(
        academicTermId: _int(json['academicTermId']),
        templateId: _int(json['templateId']),
        targetScope: _text(json['targetScope']),
        gradeKey: json['gradeKey']?.toString(),
        sectionIds: _ids(json['sectionIds']),
        feeScope: _text(json['feeScope']),
        feeMasterItemIds: _ids(json['feeMasterItemIds']),
        valueType: _text(json['valueType']),
        value: _amount(json['value']),
        reason: _text(json['reason']),
        previousApplicationId: json['previousApplicationId'] == null
            ? null
            : _int(json['previousApplicationId']),
        revoke: json['revoke'] == true,
      );
}

class WaiverGradeOption {
  const WaiverGradeOption(this.key, this.name);
  final String key, name;
}

class WaiverSectionOption {
  const WaiverSectionOption(this.id, this.gradeKey, this.name);
  final int id;
  final String gradeKey, name;
}

class WaiverApplicationOptions {
  const WaiverApplicationOptions(this.grades, this.sections);
  final List<WaiverGradeOption> grades;
  final List<WaiverSectionOption> sections;

  factory WaiverApplicationOptions.fromJson(Map<String, dynamic> json) =>
      WaiverApplicationOptions(
        _maps(json['grades'])
            .map((g) => WaiverGradeOption(_text(g['key']), _text(g['name'])))
            .toList(),
        _maps(json['sections'])
            .map(
              (s) => WaiverSectionOption(
                _int(s['id']),
                _text(s['gradeKey']),
                _text(s['name']),
              ),
            )
            .toList(),
      );
}

class WaiverFeeImpact {
  WaiverFeeImpact.fromJson(Map<String, dynamic> json)
    : assessmentId = _int(json['assessmentId']),
      feeName = _text(json['feeName']),
      assessedAmount = _amount(json['assessedAmount']),
      adjustedAmount = json['adjustedAmount'] == null
          ? null
          : _amount(json['adjustedAmount']),
      eligibleAmount = _amount(json['eligibleAmount']),
      previousDiscount = _amount(json['previousDiscount']),
      proposedDiscount = _amount(json['proposedDiscount']);

  final int assessmentId;
  final String feeName;
  final double? adjustedAmount;
  final double assessedAmount,
      eligibleAmount,
      previousDiscount,
      proposedDiscount;
}

class WaiverStudentImpact {
  WaiverStudentImpact.fromJson(Map<String, dynamic> json)
    : studentId = _text(json['customStudentId']),
      studentName = _text(json['studentName']),
      sectionName = _text(json['sectionName']),
      reason = _text(json['reason']),
      eligible = json['eligible'] == true,
      eligibleAmount = _amount(json['eligibleAmount']),
      previousDiscount = _amount(json['previousDiscount']),
      proposedDiscount = _amount(json['proposedDiscount']),
      previousPayable = _amount(json['previousPayable']),
      proposedPayable = _amount(json['proposedPayable']),
      paid = _amount(json['paid']),
      previousBalance = _amount(json['previousBalance']),
      proposedBalance = _amount(json['proposedBalance']),
      fees = _maps(json['fees']).map(WaiverFeeImpact.fromJson).toList();

  final String studentId, studentName, sectionName, reason;
  final bool eligible;
  final double eligibleAmount,
      previousDiscount,
      proposedDiscount,
      previousPayable,
      proposedPayable,
      paid,
      previousBalance,
      proposedBalance;
  final List<WaiverFeeImpact> fees;
}

class WaiverApplicationPreview {
  WaiverApplicationPreview.fromJson(Map<String, dynamic> json)
    : draft = WaiverApplicationDraft.fromJson(_map(json['definition'])),
      templateName = _text(_map(json['definition'])['templateName']),
      targetLabel = _text(_map(json['definition'])['targetLabel']),
      adjustmentType = _text(
        _map(json['definition'])['adjustmentType'],
      ).toUpperCase(),
      feeNames = (_map(json['definition'])['feeNames'] as List? ?? [])
          .map((name) => '$name')
          .toList(),
      eligibleStudents = _int(json['eligibleStudents']),
      skippedStudents = _int(json['skippedStudents']),
      totalEligibleFees = _amount(json['totalEligibleFees']),
      previousDiscount = _amount(json['previousDiscount']),
      proposedDiscount = _amount(json['proposedDiscount']),
      discountChange = _amount(json['discountChange']),
      previewToken = _text(json['previewToken']),
      students = _maps(
        json['students'],
      ).map(WaiverStudentImpact.fromJson).toList();

  final WaiverApplicationDraft draft;
  final String templateName, targetLabel, previewToken, adjustmentType;
  final List<String> feeNames;
  final int eligibleStudents, skippedStudents;
  final double totalEligibleFees,
      previousDiscount,
      proposedDiscount,
      discountChange;
  final List<WaiverStudentImpact> students;

  String get coverage =>
      draft.feeScope == 'ALL_FEES' ? 'All assessed fees' : feeNames.join(', ');
  bool get isSurcharge => adjustmentType == 'SURCHARGE';
  String get adjustmentLabel => isSurcharge ? 'Surcharge' : 'Discount';
  String get adjustmentNoun => adjustmentLabel.toLowerCase();
  String get eligibleFeesLabel => isSurcharge
      ? 'Fees eligible for surcharge'
      : 'Fees eligible for discount';
}

class WaiverAdmissionEvent {
  WaiverAdmissionEvent.fromJson(Map<String, dynamic> json)
    : outcome = _text(json['outcome']),
      impact = WaiverStudentImpact.fromJson(_map(json['impact'])),
      exemptionReason = _text(json['exemptionReason']),
      removedBy = _text(json['removedBy']),
      approvedBy = _text(json['approvedBy']),
      approvedAt = _date(json['approvedAt']);

  final String outcome, exemptionReason, removedBy, approvedBy;
  final WaiverStudentImpact impact;
  final DateTime? approvedAt;

  String get label => switch (outcome) {
    'APPLIED' => 'Applied at admission',
    'EXEMPTED' => 'Exempted at admission',
    _ => 'Skipped at admission',
  };
}

class WaiverApplication {
  WaiverApplication.fromJson(Map<String, dynamic> json)
    : id = _int(json['id']),
      groupKey = _text(json['groupKey']),
      revisionNumber = _int(json['revisionNumber']),
      changeType = _text(json['changeType']),
      status = _text(json['status']),
      version = _int(json['version']),
      requesterName = _text(json['requesterName']),
      approverName = _text(json['approverName']),
      decisionReason = _text(json['decisionReason']),
      createdAt = _date(json['createdAt']),
      decidedAt = _date(json['decidedAt']),
      canApprove = json['canApprove'] == true,
      creatorOwned = json['creatorOwned'] == true,
      canRevise = json['canRevise'] == true,
      admissionAdjustmentTotal = _amount(json['admissionAdjustmentTotal']),
      admissionAppliedStudents = _int(json['admissionAppliedStudents']),
      admissionExemptedStudents = _int(json['admissionExemptedStudents']),
      admissionSkippedStudents = _int(json['admissionSkippedStudents']),
      admissionEvents = _maps(
        json['admissionEvents'],
      ).map(WaiverAdmissionEvent.fromJson).toList(),
      preview = WaiverApplicationPreview.fromJson(_map(json['preview']));

  final int id, revisionNumber, version;
  final String groupKey,
      changeType,
      status,
      requesterName,
      approverName,
      decisionReason;
  final DateTime? createdAt, decidedAt;
  final bool canApprove, creatorOwned, canRevise;
  final WaiverApplicationPreview preview;
  final double admissionAdjustmentTotal;
  final int admissionAppliedStudents,
      admissionExemptedStudents,
      admissionSkippedStudents;
  final List<WaiverAdmissionEvent> admissionEvents;

  double get recordedAdjustmentTotal =>
      preview.proposedDiscount + admissionAdjustmentTotal;
  int get recordedEligibleStudents =>
      preview.eligibleStudents + admissionAppliedStudents;
  int get recordedSkippedStudents =>
      preview.skippedStudents +
      admissionExemptedStudents +
      admissionSkippedStudents;

  bool get isPending => status == 'PENDING_APPROVAL';
  bool get hasApprovedFinancialSnapshot =>
      status == 'ACTIVE' || status == 'SUPERSEDED' || status == 'REVOKED';
  bool get hasApprovedAdjustmentSnapshot =>
      hasApprovedFinancialSnapshot &&
      changeType != 'REVOCATION' &&
      status != 'REVOKED';
  String get statusLabel => switch (status) {
    'PENDING_APPROVAL' => 'Pending approval',
    'ACTIVE' => 'Active',
    'SUPERSEDED' => 'Superseded',
    'REVOKED' => 'Revoked',
    'REJECTED' => 'Rejected',
    'CANCELLED' => 'Withdrawn',
    _ => status,
  };
  String get changeLabel => switch (changeType) {
    'NEW' => 'Application',
    'REVISION' => 'Revision',
    'REVOCATION' => 'Revocation',
    _ => changeType,
  };
}

int _int(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
double _amount(Object? value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
String _text(Object? value) => value?.toString() ?? '';
Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};
Iterable<Map<String, dynamic>> _maps(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>() : const [];
List<int> _ids(Object? value) =>
    value is List ? value.map(_int).toList() : const [];
DateTime? _date(Object? value) {
  if (value is List && value.length >= 3) {
    final parts = value.map(_int).toList();
    return DateTime(
      parts[0],
      parts[1],
      parts[2],
      parts.length > 3 ? parts[3] : 0,
      parts.length > 4 ? parts[4] : 0,
      parts.length > 5 ? parts[5] : 0,
    );
  }
  return DateTime.tryParse(_text(value));
}
