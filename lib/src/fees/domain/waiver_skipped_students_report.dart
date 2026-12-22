import 'waiver_application_models.dart';
import 'waiver_report_csv.dart';

class WaiverSkippedStudentsReport {
  WaiverSkippedStudentsReport({
    required this.schoolId,
    required this.application,
  }) : students = List.unmodifiable(
         [
           ...application.preview.students.where(
             (student) => !student.eligible,
           ),
           for (final event in application.admissionEvents)
             if (!event.impact.eligible) event.impact,
         ]..sort((a, b) {
           final section = a.sectionName.toLowerCase().compareTo(
             b.sectionName.toLowerCase(),
           );
           if (section != 0) return section;
           final name = a.studentName.toLowerCase().compareTo(
             b.studentName.toLowerCase(),
           );
           return name == 0 ? a.studentId.compareTo(b.studentId) : name;
         }),
       ) {
    if (!application.hasApprovedAdjustmentSnapshot) {
      throw StateError(
        'The skipped-students report is available after approval.',
      );
    }
    if (students.length != application.recordedSkippedStudents) {
      throw StateError(
        'The approved student list is incomplete. Refresh the report and try again.',
      );
    }
  }

  final String schoolId;
  final WaiverApplication application;
  final List<WaiverStudentImpact> students;

  String get fileName =>
      '${application.preview.adjustmentNoun}-${application.id}-revision-${application.revisionNumber}-skipped-students.csv';

  String toCsv() {
    final preview = application.preview;
    final admissionDates = {
      for (final event in application.admissionEvents)
        event.impact.studentId: event.approvedAt,
    };
    final rows = [
      [
        'Student ID',
        'Student name',
        'Class / section',
        'Reason skipped',
        '${preview.adjustmentLabel} template',
        'Application ID',
        'Revision',
        'Approved on',
        'Target',
        'Fee coverage',
        'Academic term ID',
        'School ID',
      ],
      for (final student in students)
        [
          student.studentId,
          student.studentName,
          student.sectionName,
          student.reason,
          preview.templateName,
          '${application.id}',
          '${application.revisionNumber}',
          (admissionDates[student.studentId] ?? application.decidedAt)
                  ?.toIso8601String() ??
              '',
          preview.targetLabel,
          preview.coverage,
          '${preview.draft.academicTermId}',
          schoolId,
        ],
    ];
    return encodeWaiverReportCsv(rows);
  }
}
