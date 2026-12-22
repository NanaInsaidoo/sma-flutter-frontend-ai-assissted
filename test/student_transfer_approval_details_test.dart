import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/approvals/domain/approval_models.dart';
import 'package:school_management_app/src/approvals/presentation/approvals_screen.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  test('approval links use the stored student ID', () {
    expect(_transfer().linkedStudentId, 'STU-QA-001');
    expect(
      ApprovalItem.fromJson({
        'type': 'STUDENT_RECORD_CHANGE',
        'subtitle': 'STU-QA-002',
      }).linkedStudentId,
      'STU-QA-002',
    );
    expect(
      ApprovalItem.fromJson({
        'type': 'STUDENT_TRANSFER',
        'customStudentId': 'STU-QA-003',
      }).linkedStudentId,
      'STU-QA-003',
    );
    expect(
      ApprovalItem.fromJson({'type': 'STUDENT_TRANSFER'}).linkedStudentId,
      isEmpty,
    );
  });

  for (final width in [1200.0, 360.0]) {
    testWidgets('grade transfer details are concise at $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, width == 360 ? 720 : 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      String? action;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showApprovalItemPanel(
                  context: context,
                  item: _transfer(),
                  onAction: (value, reason) async => action = value,
                  onOpenSource: () {},
                ),
                child: const Text('Open request'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open request'));
      await tester.pumpAndSettle();

      expect(find.text('Grade change request'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Ama Mensah'), findsOneWidget);
      expect(find.text('Current class'), findsOneWidget);
      expect(find.text('Nursery 1 - Section A'), findsOneWidget);
      expect(find.text('New class'), findsOneWidget);
      expect(find.text('Nursery 2 - Section B'), findsOneWidget);
      expect(find.text('Effective date'), findsOneWidget);
      expect(find.text('15 Oct 2026'), findsOneWidget);
      expect(find.text('2026-10-15'), findsNothing);
      expect(find.text('Reason for change'), findsOneWidget);
      expect(find.text('Placement correction'), findsOneWidget);
      expect(find.text('Requester note'), findsNothing);
      expect(find.text('View additional details'), findsNothing);
      expect(find.text('Ben Asante'), findsOneWidget);
      expect(find.text('Kofi Mensah'), findsOneWidget);

      final source = find.text('View student record');
      final approve = find.text('Approve transfer');
      await tester.ensureVisible(source);
      await tester.pumpAndSettle();
      expect(approve.hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(approve).dy - tester.getBottomLeft(source).dy,
        inInclusiveRange(0, 70),
      );
      await tester.tap(approve);
      await tester.pumpAndSettle();
      expect(action, 'APPROVE');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('requester sees the same transfer details and withdraw action', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showApprovalItemPanel(
                context: context,
                item: _transfer(requester: true),
                onAction: (_, _) async {},
              ),
              child: const Text('Open request'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open request'));
    await tester.pumpAndSettle();
    expect(find.text('Ama Mensah'), findsOneWidget);
    expect(find.text('15 Oct 2026'), findsOneWidget);
    expect(find.text('Withdraw request'), findsOneWidget);
    expect(find.text('Approve transfer'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

ApprovalItem _transfer({bool requester = false}) => ApprovalItem.fromJson({
  'key': 'STUDENT_TRANSFER:77',
  'type': 'STUDENT_TRANSFER',
  'entityId': 77,
  'category': 'Student transfers',
  'title': 'Grade change · Ama Mensah',
  'subtitle': 'Nursery 1 - Section A → Nursery 2 - Section B',
  'status': 'PENDING_APPROVAL',
  'requesterName': 'Ben Asante',
  'approverName': 'Kofi Mensah',
  'requesterNote': 'Placement correction',
  'reason': 'Placement correction',
  'submittedAt': '2026-10-14T09:00:00',
  'academicPeriod': 'First Term · 2026/2027',
  'canApprove': !requester,
  'canReject': !requester,
  'canWithdraw': requester,
  'sourcePage': 'students',
  'detailSections': [
    {
      'title': 'Transfer request',
      'entries': [
        {
          'fields': [
            {'label': 'Student', 'value': 'Ama Mensah'},
            {'label': 'Student ID', 'value': 'STU-QA-001'},
            {'label': 'From', 'value': 'Nursery 1 - Section A'},
            {'label': 'To', 'value': 'Nursery 2 - Section B'},
            {'label': 'Effective date', 'value': '2026-10-15'},
            {'label': 'Reason', 'value': 'Placement correction'},
          ],
        },
      ],
    },
  ],
});
