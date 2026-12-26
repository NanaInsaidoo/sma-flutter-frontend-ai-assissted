import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/common/approver_picker.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  testWidgets(
    'single approver field validates and supports a long searchable list',
    (tester) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      final formKey = GlobalKey<FormState>();
      final options = [
        for (var id = 1; id <= 60; id++)
          ApproverOption(
            value: id,
            name: 'Staff member $id',
            role: id == 59 ? 'BURSAR' : 'ADMINISTRATOR',
          ),
      ];
      int? selected;
      int? submitted;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => StatefulBuilder(
                    builder: (context, setState) => AlertDialog(
                      title: const Text('Assign approver'),
                      scrollable: true,
                      content: SizedBox(
                        width: 420,
                        child: Form(
                          key: formKey,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ApproverFormField<int>(
                                key: const Key('test-approver'),
                                value: selected,
                                options: options,
                                onChanged: (value) =>
                                    setState(() => selected = value),
                                validator: (value) => value == null
                                    ? 'Select an approver.'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              const TextField(
                                decoration: InputDecoration(
                                  labelText: 'Reason',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () {
                            if (!formKey.currentState!.validate()) return;
                            submitted = selected;
                            Navigator.pop(context);
                          },
                          child: const Text('Submit'),
                        ),
                      ],
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final submit = find.widgetWithText(FilledButton, 'Submit');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Select an approver.'), findsOneWidget);
      expect(submitted, isNull);

      final field = find.byKey(const Key('test-approver'));
      await tester.tap(field);
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('approver-picker-search'));
      expect(search, findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      expect(submit.hitTestable(), findsOneWidget);
      await tester.ensureVisible(search);
      await tester.enterText(search, 'bursar');
      await tester.pumpAndSettle();
      final match = find.widgetWithText(RadioListTile<int>, 'Staff member 59');
      await tester.ensureVisible(match);
      await tester.tap(match);
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      expect(find.text('Staff member 59 · Bursar'), findsOneWidget);
      expect(find.text('Select an approver.'), findsNothing);
      expect(submitted, isNull);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(submitted, 59);
    },
  );

  testWidgets(
    'pop-up searches a long list and keeps the selected approver on dismissal',
    (tester) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      int? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ApproverFormField<int>(
                openInPopup: true,
                options: [
                  for (var id = 1; id <= 100; id++)
                    ApproverOption(
                      value: id,
                      name: 'Staff member $id',
                      role: id == 99 ? 'HEAD_TEACHER' : 'ADMINISTRATOR',
                    ),
                ],
                value: selected,
                onChanged: (value) => setState(() => selected = value),
              ),
            ),
          ),
        ),
      );
      final search = find.byKey(const Key('approver-picker-search'));
      await tester.tap(find.text('Choose approver'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(search.hitTestable(), findsOneWidget);
      await tester.enterText(search, 'mEmBer 100');
      await tester.pumpAndSettle();
      expect(find.text('Staff member 100'), findsOneWidget);
      await tester.enterText(search, 'head teacher');
      await tester.pumpAndSettle();
      expect(find.text('Staff member 100'), findsNothing);
      await tester.tap(find.text('Staff member 99'));
      await tester.pumpAndSettle();
      expect(selected, 99);
      expect(search, findsNothing);
      await tester.tap(find.text('Staff member 99 · Head teacher'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      await tester.tap(find.byTooltip('Close approver picker'));
      await tester.pumpAndSettle();
      expect(selected, 99);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('single approver field follows a reset from the parent', (
    tester,
  ) async {
    int? selected = 1;
    final key = GlobalKey<FormFieldState<int>>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                ApproverFormField<int>(
                  key: key,
                  value: selected,
                  options: const [
                    ApproverOption(value: 1, name: 'First approver'),
                    ApproverOption(value: 2, name: 'Second approver'),
                  ],
                  onChanged: (value) => setState(() => selected = value),
                ),
                TextButton(
                  onPressed: () => setState(() => selected = null),
                  child: const Text('Clear selection'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(key.currentState!.value, 1);
    await tester.tap(find.text('Clear selection'));
    await tester.pumpAndSettle();
    expect(key.currentState!.value, isNull);
    expect(find.text('Choose approver'), findsOneWidget);
  });

  test('editable field outlines have distinct contrast against their fill', () {
    final theme = AppTheme.light.inputDecorationTheme;
    final border = (theme.enabledBorder! as OutlineInputBorder).borderSide;
    final fill = WidgetStateProperty.resolveAs(
      theme.fillColor!,
      <WidgetState>{},
    );
    final contrast =
        (fill.computeLuminance() + 0.05) /
        (border.color.computeLuminance() + 0.05);
    expect(contrast, greaterThanOrEqualTo(3));
    expect(border.width, greaterThanOrEqualTo(1.2));
    expect(
      (theme.focusedBorder! as OutlineInputBorder).borderSide.width,
      greaterThan(border.width),
    );
  });
}
