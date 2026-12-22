import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/admissions/domain/admission_approvers.dart';
import 'package:school_management_app/src/admissions/presentation/admission_approver_dialog.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  final dropdown = find.byKey(const Key('admission-approvers-dropdown'));
  final list = find.byKey(const Key('approver-picker-list'));
  final search = find.byKey(const Key('approver-picker-search'));
  Finder approver(int id) => find.byKey(ValueKey(id));

  Future<void> openPicker(
    WidgetTester tester, {
    required AdmissionApproverOptions options,
    required ValueChanged<List<int>?> onResult,
    bool changing = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                onResult(
                  await showAdmissionApproverPicker(
                    context: context,
                    options: options,
                    changing: changing,
                  ),
                );
              },
              child: const Text('Open picker'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
  }

  testWidgets('expanded picker leaves submission actions accessible', (
    tester,
  ) async {
    List<int>? result;
    final options = AdmissionApproverOptions.fromJson({
      'approvers': [
        {'id': 1, 'name': 'Ben Benasco', 'role': 'ADMINISTRATOR'},
      ],
    });
    await openPicker(tester, options: options, onResult: (ids) => result = ids);

    final send = find.widgetWithText(FilledButton, 'Send for approval');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(tester.getRect(list).bottom, lessThan(tester.getRect(send).top));
    await tester.tap(approver(1));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(approver(1)).value, isTrue);
    expect(send.hitTestable(), findsOneWidget);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);

    // The picker can remain expanded while submitting the selection.
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(result, [1]);
  });

  testWidgets(
    'long approver list scrolls and retains selections while searching',
    (tester) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      List<int>? result;
      final options = AdmissionApproverOptions.fromJson({
        'approvers': [
          for (var id = 1; id <= 50; id++)
            {
              'id': id,
              'name': 'Approver $id',
              'role': id == 37 ? 'BURSAR' : 'ADMINISTRATOR',
            },
        ],
        'selectedIds': [1, 99],
      });
      await openPicker(
        tester,
        options: options,
        onResult: (ids) => result = ids,
        changing: true,
      );
      final save = find.widgetWithText(FilledButton, 'Save approvers');
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      expect(tester.getSize(list).height, lessThanOrEqualTo(320));
      expect(tester.widget<CheckboxListTile>(approver(1)).value, isTrue);
      await tester.drag(list, const Offset(0, -200));
      await tester.pumpAndSettle();
      final scrollableList = find.descendant(
        of: list,
        matching: find.byType(ListView),
      );
      expect(
        tester.widget<ListView>(scrollableList).controller!.offset,
        greaterThan(0),
      );
      expect(save.hitTestable(), findsOneWidget);

      await tester.enterText(search, 'BURSAR');
      await tester.pumpAndSettle();
      expect(approver(37), findsOneWidget);
      await tester.tap(approver(37));
      await tester.pumpAndSettle();
      expect(find.text('2 approvers selected'), findsOneWidget);
      await tester.enterText(search, 'Approver 1');
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(approver(1)).value, isTrue);
      await tester.enterText(search, 'missing name');
      await tester.pumpAndSettle();
      expect(find.text('No approvers match your search.'), findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);

      // A mobile keyboard may shorten the available space.
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pumpAndSettle();
      expect(save.hitTestable(), findsOneWidget);
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(450));
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(result, [1, 37]);
    },
  );
}
