import 'waiver_application_models.dart';
import 'waiver_report_csv.dart';

class WaiverFeeTotals {
  const WaiverFeeTotals({
    required this.feeName,
    required this.eligibleFees,
    required this.adjustmentAmount,
  });

  final String feeName;
  final double eligibleFees, adjustmentAmount;
}

/// The stored submission or approval snapshot for one specific application.
class WaiverFinancialReport {
  WaiverFinancialReport({
    required this.schoolId,
    required this.application,
    this.schoolName = '',
    this.termLabel = '',
    DateTime? generatedAt,
  }) : generatedAt = generatedAt ?? DateTime.now(),
       students = List.unmodifiable(
         [...application.preview.students]..sort((a, b) {
           final name = a.studentName.toLowerCase().compareTo(
             b.studentName.toLowerCase(),
           );
           return name == 0 ? a.studentId.compareTo(b.studentId) : name;
         }),
       ) {
    final affected = students.where((student) => student.eligible).length;
    if (affected != preview.eligibleStudents ||
        students.length - affected != preview.skippedStudents) {
      throw StateError(
        'The recorded student list is incomplete. Refresh the report and try again.',
      );
    }
  }

  final String schoolId, schoolName, termLabel;
  final WaiverApplication application;
  final DateTime generatedAt;
  final List<WaiverStudentImpact> students;

  WaiverApplicationPreview get preview => application.preview;
  bool get approved => application.hasApprovedFinancialSnapshot;
  DateTime? get snapshotAt =>
      approved ? application.decidedAt : application.createdAt;
  String get snapshotLabel =>
      approved ? 'Approved financial snapshot' : 'Submitted financial snapshot';
  String get payableLabel => approved ? 'Final payable' : 'Proposed payable';
  static const payableExplanation =
      'Payable includes all term fees and existing adjustments.';
  String get schoolLabel => schoolName.isEmpty ? schoolId : schoolName;
  String get academicTermLabel =>
      termLabel.isEmpty ? 'Term ${preview.draft.academicTermId}' : termLabel;
  String get affectedLabel => application.changeType == 'NEW'
      ? 'Eligible students'
      : 'Affected students';
  String get reductionLabel {
    if (preview.draft.revoke) {
      return 'Revoke previously approved ${preview.adjustmentNoun}';
    }
    final value = preview.draft.value.toStringAsFixed(2);
    return preview.draft.valueType == 'PERCENTAGE'
        ? '$value%'
        : 'GHS $value per student';
  }

  String get fileNameBase =>
      '${preview.adjustmentNoun}-${application.id}-revision-${application.revisionNumber}-financial-impact';

  double get adjustmentTotal => preview.proposedDiscount;

  late final double totalPayable = _sumMoney(
    students.map((student) => student.proposedPayable),
  );

  String studentResult(WaiverStudentImpact student) {
    if (!student.eligible) return 'Skipped';
    if (student.proposedDiscount == 0) {
      return approved ? 'Removed' : 'To be removed';
    }
    return approved ? 'Applied' : 'Eligible';
  }

  double eligibleFeesFor(WaiverStudentImpact student) =>
      student.eligible ? student.eligibleAmount : 0;

  late final List<WaiverFeeTotals> feeTotals = _feeTotals();

  List<WaiverFeeTotals> _feeTotals() {
    final byFee = <String, List<WaiverFeeImpact>>{};
    for (final student in students.where((student) => student.eligible)) {
      for (final fee in student.fees) {
        byFee.putIfAbsent(fee.feeName, () => []).add(fee);
      }
    }
    final names = byFee.keys.toList()..sort();
    return List.unmodifiable([
      for (final name in names)
        WaiverFeeTotals(
          feeName: name,
          eligibleFees: _sumMoney(
            byFee[name]!.map((fee) => fee.eligibleAmount),
          ),
          adjustmentAmount: _sumMoney(
            byFee[name]!.map((fee) => fee.proposedDiscount),
          ),
        ),
    ]);
  }

  Map<String, String> get metadata => {
    'School': schoolLabel,
    'School ID': schoolId,
    'Academic term': academicTermLabel,
    'Academic term ID': '${preview.draft.academicTermId}',
    '${preview.adjustmentLabel} template': preview.templateName,
    'Adjustment type': preview.adjustmentLabel,
    'Application ID': '${application.id}',
    'Revision': '${application.revisionNumber}',
    'Change type': application.changeLabel,
    'Status': application.statusLabel,
    'Snapshot type': snapshotLabel,
    'Snapshot recorded at': formatWaiverReportDate(snapshotAt),
    'Report generated at': formatWaiverReportDate(generatedAt),
    'Target': preview.targetLabel,
    'Fee coverage': preview.coverage,
    'Adjustment value': reductionLabel,
    'Requested by': application.requesterName,
    'Submitted at': formatWaiverReportDate(application.createdAt),
    'Approver': application.approverName,
    if (application.decidedAt != null)
      'Decision date': formatWaiverReportDate(application.decidedAt),
    if (preview.draft.previousApplicationId != null)
      'Previous application ID': '${preview.draft.previousApplicationId}',
    'Application reason': preview.draft.reason,
    if (application.decisionReason.isNotEmpty)
      'Decision reason': application.decisionReason,
  };

  String toCsv() {
    final rows = <List<Object>>[
      ['${preview.adjustmentLabel} financial impact report'],
      for (final entry in metadata.entries) [entry.key, entry.value],
      ['Currency', 'GHS'],
      [affectedLabel, preview.eligibleStudents],
      ['Skipped students', preview.skippedStudents],
      ['Financial summary (GHS)'],
      ['Eligible fees', preview.totalEligibleFees],
      ['Total ${preview.adjustmentNoun}', adjustmentTotal],
      [payableLabel, totalPayable],
      [payableExplanation],
      [],
      ['Student impact (GHS)'],
      [
        'Student ID',
        'Student name',
        'Class / section',
        'Result',
        'Reason',
        'Eligible fees',
        preview.adjustmentLabel,
        payableLabel,
      ],
      for (final student in students)
        [
          student.studentId,
          student.studentName,
          student.sectionName,
          studentResult(student),
          student.reason,
          eligibleFeesFor(student),
          student.proposedDiscount,
          student.proposedPayable,
        ],
      [],
      if (feeTotals.isNotEmpty) ...[
        ['${preview.adjustmentLabel} by fee (GHS)'],
        ['Fee', 'Eligible fees', preview.adjustmentLabel],
        for (final fee in feeTotals)
          [fee.feeName, fee.eligibleFees, fee.adjustmentAmount],
        [],
      ],
      ['Individual fee allocations (GHS)'],
      [
        'Student ID',
        'Student name',
        'Class / section',
        'Fee',
        'Assessment ID',
        'Eligible fees',
        preview.adjustmentLabel,
      ],
      for (final student in students)
        for (final fee in student.fees)
          [
            student.studentId,
            student.studentName,
            student.sectionName,
            fee.feeName,
            fee.assessmentId == 0 ? '' : '${fee.assessmentId}',
            student.eligible ? fee.eligibleAmount : 0.0,
            fee.proposedDiscount,
          ],
      if (application.admissionEvents.isNotEmpty) ...[
        [],
        ['Admissions after approval (GHS)'],
        [
          'Additional ${preview.adjustmentNoun}',
          application.admissionAdjustmentTotal,
        ],
        [
          'Total applied ${preview.adjustmentNoun}',
          application.recordedAdjustmentTotal,
        ],
        [
          'Student ID',
          'Student name',
          'Class / section',
          'Outcome',
          'Reason',
          'Eligible fees',
          preview.adjustmentLabel,
          'Payable with adjustment',
          'Removed by',
          'Approved by',
          'Admission decision date',
        ],
        for (final event in application.admissionEvents)
          [
            event.impact.studentId,
            event.impact.studentName,
            event.impact.sectionName,
            event.label,
            event.impact.reason,
            eligibleFeesFor(event.impact),
            event.impact.proposedDiscount,
            event.impact.proposedPayable,
            event.removedBy,
            event.approvedBy,
            formatWaiverReportDate(event.approvedAt),
          ],
      ],
    ];
    final width = rows.fold(
      0,
      (max, row) => row.length > max ? row.length : max,
    );
    return encodeWaiverReportCsv(
      rows.map((row) => [...row, ...List.filled(width - row.length, '')]),
    );
  }
}

// Accumulate pesewas so totals reconcile exactly to the recorded fee amounts.
double _sumMoney(Iterable<double> values) =>
    values.fold<int>(0, (total, value) => total + (value * 100).round()) / 100;

String formatWaiverReportDate(DateTime? value) {
  if (value == null) return 'Not recorded';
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
  String two(int part) => part.toString().padLeft(2, '0');
  return '${two(value.day)} ${months[value.month - 1]} ${value.year}, ${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
}
