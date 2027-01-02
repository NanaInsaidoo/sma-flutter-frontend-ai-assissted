import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/assessments/presentation/report_dashboard_rules.dart';

void main() {
  group('report dashboard status', () {
    test('uses only the three official lifecycle statuses', () {
      expect(normalizeReportStatus('GENERATED'), 'Generated');
      expect(normalizeReportStatus('published'), 'Published');
      expect(normalizeReportStatus('NOT_GENERATED'), 'Not Generated');
      expect(normalizeReportStatus('UPDATE_REQUIRED'), 'Update required');
      expect(
        normalizeReportStatus('PUBLISHED_UPDATE_REQUIRED'),
        'Published · update required',
      );
      expect(
        normalizeReportStatus('Published · update required'),
        'Published · update required',
      );
      expect(normalizeReportStatus('DRAFT'), 'Not Generated');
      expect(normalizeReportStatus(null), 'Not Generated');
    });

    test('allows distribution only after publication', () {
      expect(canDistributeReport('PUBLISHED'), isTrue);
      expect(canDistributeReport('Published'), isTrue);
      expect(canDistributeReport('GENERATED'), isFalse);
      expect(canDistributeReport('NOT_GENERATED'), isFalse);
      expect(canDistributeReport(null), isFalse);
      expect(canDistributeReport('PUBLISHED_UPDATE_REQUIRED'), isFalse);
    });

    test('stale published reports retain their published history', () {
      expect(reportHasPublishedVersion('PUBLISHED'), isTrue);
      expect(reportHasPublishedVersion('PUBLISHED_UPDATE_REQUIRED'), isTrue);
      expect(reportHasPublishedVersion('Published · update required'), isTrue);
      expect(reportHasPublishedVersion('GENERATED'), isFalse);
      expect(reportHasPublishedVersion('UPDATE_REQUIRED'), isFalse);
    });

    test('recognizes generated and stale report versions', () {
      expect(reportHasGeneratedVersion('GENERATED'), isTrue);
      expect(reportHasGeneratedVersion('UPDATE_REQUIRED'), isTrue);
      expect(reportHasGeneratedVersion('PUBLISHED_UPDATE_REQUIRED'), isTrue);
      expect(reportHasGeneratedVersion('NOT_GENERATED'), isFalse);
      expect(reportNeedsUpdate('UPDATE_REQUIRED'), isTrue);
      expect(reportNeedsUpdate('PUBLISHED_UPDATE_REQUIRED'), isTrue);
      expect(reportNeedsUpdate('PUBLISHED'), isFalse);
    });

    test('allows generated and verified regenerated reports to publish', () {
      expect(reportStatusCanBePublished('GENERATED'), isTrue);
      expect(reportStatusCanBePublished('NOT_GENERATED'), isFalse);
      expect(reportStatusCanBePublished('PUBLISHED'), isFalse);
      expect(
        reportStatusCanBePublished(
          'PUBLISHED_UPDATE_REQUIRED',
          republishRequired: true,
        ),
        isTrue,
      );
      expect(
        reportStatusCanBePublished(
          'PUBLISHED_UPDATE_REQUIRED',
          republishRequired: true,
          regenerationRequired: true,
        ),
        isFalse,
      );
    });

    test('describes all, selected and mixed bulk publication actions', () {
      expect(
        bulkPublishLabel(selectedCount: 0, eligibleCount: 4),
        'Publish Results (4)',
      );
      expect(
        bulkPublishLabel(selectedCount: 2, eligibleCount: 2),
        'Publish (2)',
      );
      expect(
        bulkPublishLabel(selectedCount: 4, eligibleCount: 2),
        'Publish (2)',
      );
    });

    test(
      'bulk correction actions follow the approval and regeneration stages',
      () {
        expect(reportCorrectionCanRegenerate('PENDING'), isFalse);
        expect(
          reportCorrectionCanRegenerate('APPROVED_REGENERATION_REQUIRED'),
          isTrue,
        );
        expect(reportCorrectionCanRegenerate('REGENERATION_FAILED'), isTrue);
        expect(
          reportCorrectionCanRegenerate('REGENERATED_AWAITING_PUBLICATION'),
          isFalse,
        );
        expect(reportCorrectionCanRepublish('PENDING'), isFalse);
        expect(
          reportCorrectionCanRepublish('APPROVED_REGENERATION_REQUIRED'),
          isFalse,
        );
        expect(
          reportCorrectionCanRepublish('REGENERATED_AWAITING_PUBLICATION'),
          isTrue,
        );
        expect(reportCorrectionCanRepublish('PUBLICATION_FAILED'), isTrue);
      },
    );
  });

  group('report readiness summary', () {
    test(
      'publishing waits for generated results and progression is optional',
      () {
        expect(reportProgressionDecision(' Basic 5 '), 'Basic 5');
        expect(reportProgressionDecision('Pending review'), isNull);
        expect(reportProgressionDecision(' '), isNull);
        for (final value in [
          null,
          'Pending review',
          'No progression',
          'Repeat current grade',
          'KG1',
        ]) {
          expect(isPromotionDecision(value, 'KG1'), isFalse);
        }
        expect(isPromotionDecision('KG2', 'KG1'), isTrue);
        expect(isPromotionDecision('Graduate', 'JHS 3'), isTrue);
        expect(
          classPublicationBlocker(missingResults: 2),
          'Generate results for 2 students before publishing.',
        );
        expect(
          classPublicationBlocker(missingResults: 1),
          'Generate results for 1 student before publishing.',
        );
        expect(classPublicationBlocker(missingResults: 0), isNull);
      },
    );

    test('shows ready when no requirements are pending', () {
      expect(summarizeReportReadiness(const []), 'Ready');
    });

    test('shows the only pending requirement', () {
      expect(
        summarizeReportReadiness(const ['Teacher remark pending']),
        'Teacher remark pending',
      );
    });

    test('shows the first requirement and number of additional blockers', () {
      expect(
        summarizeReportReadiness(const [
          'Grades incomplete',
          'Evaluation pending',
          'Progression decision pending',
        ]),
        'Grades incomplete · +2 more',
      );
    });
  });
}
