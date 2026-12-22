typedef AdmissionFeeLine = ({
  String key,
  String name,
  double amount,
  String due,
});
typedef AdmissionRequirementLine = ({
  String name,
  String quantity,
  String unit,
  bool optional,
  String due,
  String instructions,
});

class AdmissionAdjustment {
  const AdmissionAdjustment(this.feeKey, this.amount, this.note);

  final String feeKey;
  final double amount;
  final String note;

  Map<String, dynamic> toJson() => {
    'feeKey': feeKey,
    'amount': amount,
    'note': note,
  };
}

class AdmissionGroupExemption {
  const AdmissionGroupExemption(this.applicationId, this.reason);

  final int applicationId;
  final String reason;

  Map<String, dynamic> toJson() => {
    'applicationId': applicationId,
    'reason': reason,
  };
}

class AdmissionGroupAdjustment {
  AdmissionGroupAdjustment.fromJson(Map<dynamic, dynamic> json)
    : applicationId = (json['applicationId'] as num?)?.toInt() ?? 0,
      name = AdmissionFinances._text(json['name']),
      target = AdmissionFinances._text(json['target']),
      isSurcharge = json['adjustmentType'] == 'SURCHARGE',
      amount = AdmissionFinances._amount(json['amount']),
      skippedReason = AdmissionFinances._text(json['skippedReason']),
      exemption = json['exemption'] is Map
          ? AdmissionGroupExemption(
              (json['applicationId'] as num?)?.toInt() ?? 0,
              AdmissionFinances._text((json['exemption'] as Map)['reason']),
            )
          : null;

  final int applicationId;
  final String name, target, skippedReason;
  final bool isSurcharge;
  final double amount;
  final AdmissionGroupExemption? exemption;

  String get label => isSurcharge ? 'Surcharge' : 'Discount';
  double get effectiveAmount => exemption == null ? amount : 0;
}

class AdmissionFinances {
  AdmissionFinances.fromJson(Map<String, dynamic> json) {
    final review = Map<String, dynamic>.from(json['review'] as Map? ?? {});
    scheduleVersion = _text(review['scheduleVersion']);
    draftVersion = review['draftVersion'] as String?;
    termName = _text(review['termName']);
    placement = _text(review['placement']);
    feesPublished = review['feesPublished'] == true;
    needsReview = json['needsReview'] == true;
    canEditAdjustments = json['canEditAdjustments'] == true;
    canEditGroupAdjustments = json['canEditGroupAdjustments'] == true;
    canApprove = json['canApprove'] == true;
    canDecide = json['canDecide'] != false;
    canWithdraw = json['canWithdraw'] != false;
    canReturnForChanges = json['canReturnForChanges'] == true;
    returnedForChanges = json['returnedForChanges'] == true;
    reviewNote = _text(json['reviewNote']);
    fees = _rows(review['fees'])
        .map(
          (row) => (
            key: _text(row['key']),
            name: _text(row['name']),
            amount: _amount(row['amount']),
            due: _dateText(row['dueDate']),
          ),
        )
        .toList();
    requirements = _rows(review['requirements'])
        .map(
          (row) => (
            name: _text(row['name']),
            quantity: _text(row['quantity']),
            unit: _text(row['unit']),
            optional: row['optional'] == true,
            due: _dateText(row['dueDate']),
            instructions: _text(row['instructions']),
          ),
        )
        .toList();
    adjustments = _rows(review['adjustments'])
        .map(
          (row) => AdmissionAdjustment(
            _text(row['feeKey']),
            _amount(row['amount']),
            _text(row['note']),
          ),
        )
        .toList();
    groupAdjustments = _rows(
      review['groupAdjustments'],
    ).map(AdmissionGroupAdjustment.fromJson).toList();
    note = _text(review['note']);
  }

  late final String scheduleVersion, termName, placement, note;
  late final String? draftVersion;
  late final bool feesPublished, needsReview, canEditAdjustments, canApprove;
  late final bool canEditGroupAdjustments;
  late final bool canDecide,
      canWithdraw,
      canReturnForChanges,
      returnedForChanges;
  late final String reviewNote;
  late final List<AdmissionFeeLine> fees;
  late final List<AdmissionRequirementLine> requirements;
  late final List<AdmissionAdjustment> adjustments;
  late final List<AdmissionGroupAdjustment> groupAdjustments;

  double get baseTotal => fees.fold(0, (sum, fee) => sum + fee.amount);
  double get groupTotal =>
      groupAdjustments.fold(0, (sum, group) => sum + group.effectiveAmount);
  List<AdmissionGroupExemption> get groupExemptions => groupAdjustments
      .map((group) => group.exemption)
      .whereType<AdmissionGroupExemption>()
      .toList();

  Map<String, dynamic> savePayload(
    List<AdmissionAdjustment> entries,
    String note, {
    List<AdmissionGroupExemption>? exemptions,
  }) => {
    'scheduleVersion': scheduleVersion,
    'draftVersion': draftVersion,
    'adjustments': entries.map((entry) => entry.toJson()).toList(),
    'note': note,
    if (groupAdjustments.isNotEmpty || exemptions != null)
      'groupExemptions': (exemptions ?? groupExemptions)
          .map((entry) => entry.toJson())
          .toList(),
  };

  Map<String, dynamic> reviewExemptionsPayload(
    String? reviewVersion,
    List<AdmissionGroupExemption> exemptions,
  ) => {
    'scheduleVersion': scheduleVersion,
    'draftVersion': draftVersion,
    'reviewVersion': reviewVersion,
    'groupExemptions': exemptions.map((entry) => entry.toJson()).toList(),
  };

  static Iterable<Map> _rows(Object? value) =>
      value is List ? value.whereType<Map>() : const [];
  static String _text(Object? value) => value?.toString().trim() ?? '';
  static double _amount(Object? value) => double.tryParse(_text(value)) ?? 0;
  static String _dateText(Object? value) {
    final DateTime? date =
        value is List &&
            value.length >= 3 &&
            value.take(3).every((part) => part is int)
        ? DateTime(value[0] as int, value[1] as int, value[2] as int)
        : DateTime.tryParse(_text(value));
    if (date == null) return '';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }
}
