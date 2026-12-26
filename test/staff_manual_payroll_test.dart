import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:school_management_app/src/staff/data/staff_api_client.dart';
import 'package:school_management_app/src/staff/presentation/staff_screen.dart';

void main() {
  testWidgets(
    'manual onboarding captures payment details and clear employment references',
    (tester) async {
      final api = _FakeStaffApi();
      await _openReferenceStep(tester, api);
      await tester.tap(find.text('Add reference'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(_field('Organization *')).decoration?.hintText,
        'Employer or institution',
      );
      expect(find.text('Previous school'), findsNothing);
      expect(find.text('Can we contact this person?'), findsOneWidget);
      expect(find.text('Yes'), findsOneWidget);
      expect(find.text('No'), findsOneWidget);
      await tester.enterText(_field('Full name *'), 'Ama Mensah');
      await tester.enterText(_field('Job title *'), 'Operations manager');
      await tester.tap(find.text('Finish staff'));
      await tester.pumpAndSettle();
      expect(
        find.text('Reference 1 · Organization is required.'),
        findsOneWidget,
      );
      expect(find.text('Organization is required.'), findsOneWidget);
      expect(find.text('Phone number is required.'), findsOneWidget);
      expect(find.text('Email address is required.'), findsOneWidget);
      expect(api.savedReferences, isEmpty);

      await tester.ensureVisible(_field('Organization *'));
      await tester.enterText(_field('Organization *'), 'Harriet Trading Ltd');
      await tester.enterText(_field('Phone *'), '+233241234567');
      await tester.enterText(_field('Email *'), 'ama@example.com');
      expect(_field('Relationship *'), findsNothing);
      final relationship = find.byKey(
        const ValueKey('reference-relationship-0'),
      );
      await tester.ensureVisible(relationship);
      await tester.tap(relationship);
      await tester.pumpAndSettle();
      expect(find.text('Former supervisor'), findsOneWidget);
      expect(find.text('Former colleague'), findsOneWidget);
      await tester.tap(find.text('Other').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        _field('Relationship details (optional)'),
        'Industry association mentor',
      );
      await tester.tap(relationship);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Former supervisor').last);
      await tester.pumpAndSettle();
      expect(_field('Relationship details (optional)'), findsNothing);
      expect(_field('Duration known *'), findsNothing);
      final duration = find.byKey(const ValueKey('reference-duration-0'));
      await tester.ensureVisible(duration);
      await tester.tap(duration);
      await tester.pumpAndSettle();
      expect(find.text('0 to 6 months'), findsOneWidget);
      expect(find.text('6 months to 1 year'), findsOneWidget);
      expect(find.text('More than 5 years'), findsOneWidget);
      expect(find.text('Not known'), findsOneWidget);
      await tester.tap(find.text('3 years').last);
      await tester.pumpAndSettle();
      final contactChoice = find.byType(SegmentedButton<bool>);
      await tester.ensureVisible(contactChoice);
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(tester.widget<SegmentedButton<bool>>(contactChoice).selected, {
        false,
      });
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      expect(tester.widget<SegmentedButton<bool>>(contactChoice).selected, {
        true,
      });
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(find.text('Organization is required.'), findsNothing);
      expect(find.text('Phone number is required.'), findsNothing);
      await tester.ensureVisible(find.text('Add reference'));
      await tester.tap(find.text('Add reference'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish staff'));
      await tester.pumpAndSettle();

      expect(
        api.savedReferences.single['referenceOrganization'],
        'Harriet Trading Ltd',
      );
      expect(
        api.savedReferences.single['relationshipToApplicant'],
        'Former supervisor',
      );
      expect(api.savedReferences.single['durationKnown'], '3 years');
      expect(api.savedReferences.single['canBeContacted'], isFalse);
      expect(api.referenceBatchCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('staff onboarding can finish without adding a reference', (
    tester,
  ) async {
    final api = _FakeStaffApi(smsAvailable: true, smsRoutedToTestEmail: true);
    await _openReferenceStep(tester, api);

    expect(find.textContaining('References are optional'), findsOneWidget);
    expect(_field('Full name *'), findsNothing);
    await tester.tap(find.text('Finish staff'));
    await tester.pumpAndSettle();

    expect(find.text('Add staff manually'), findsNothing);
    expect(api.referenceBatchCalls, 0);
    expect(api.savedReferences, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'keeps the five reference cap and allows removing incomplete references',
    (tester) async {
      final api = _FakeStaffApi();
      await _openReferenceStep(tester, api);

      final addReference = find
          .ancestor(
            of: find.text('Add reference'),
            matching: find.byWidgetPredicate(
              (widget) => widget is OutlinedButton,
            ),
          )
          .first;
      for (var index = 0; index < 5; index++) {
        await tester.ensureVisible(addReference);
        await tester.tap(addReference);
        await tester.pumpAndSettle();
      }
      expect(_field('Full name *'), findsNWidgets(5));
      expect(tester.widget<OutlinedButton>(addReference).onPressed, isNull);
      final firstName = _field('Full name *').first;
      await tester.ensureVisible(firstName);
      await tester.enterText(firstName, 'Incomplete referee');
      await tester.tap(find.text('Finish staff'));
      await tester.pumpAndSettle();
      expect(find.text('Reference 1 · Job title is required.'), findsOneWidget);
      final removeReference = find.byTooltip('Remove reference 1');
      await tester.ensureVisible(removeReference);
      await tester.tap(removeReference);
      await tester.pumpAndSettle();
      expect(_field('Full name *'), findsNWidgets(4));
      expect(tester.widget<OutlinedButton>(addReference).onPressed, isNotNull);
      await tester.tap(find.text('Finish staff'));
      await tester.pumpAndSettle();
      expect(api.referenceBatchCalls, 0);
      expect(find.text('Add staff manually'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _openReferenceStep(WidgetTester tester, _FakeStaffApi api) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StaffScreen(
          openAddStaffOnLoad: true,
          customSchoolId: 'SCH-1',
          accessToken: 'token',
          apiClient: api,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  await tester.tap(find.text('Add manually'));
  await tester.pumpAndSettle();

  await tester.enterText(_field('First name *'), 'Sena');
  await tester.enterText(_field('Last name *'), 'Owusu');
  await tester.enterText(_field('Phone *'), '+233241234567');
  await tester.enterText(_field('Email (optional)'), 'sena@example.com');
  await tester.tap(_field('Date of birth *'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('staff-job-title')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Teacher').last);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Continue'));
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();

  await tester.tap(find.text('Department *'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Teaching').last);
  await tester.pumpAndSettle();
  final employmentType = find.byKey(const ValueKey('staff-employment-type'));
  final startDate = _field('Expected start date *');
  expect(
    tester.getRect(startDate).top - tester.getRect(employmentType).bottom,
    greaterThanOrEqualTo(12),
  );
  await tester.tap(startDate);
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Continue'));
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();

  expect(find.text('Send activation code'), findsOneWidget);
  expect(find.text('+233241234567'), findsWidgets);
  expect(find.text('sena@example.com'), findsWidgets);
  final sms = find.widgetWithText(RadioListTile<String>, 'Phone (SMS)');
  expect(
    tester.widget<RadioListTile<String>>(sms).groupValue,
    api.smsAvailable ? 'SMS' : 'EMAIL',
  );
  if (api.smsRoutedToTestEmail) {
    expect(
      find.text(
        'Test mode: the SMS code is delivered to the configured test email inbox.',
      ),
      findsOneWidget,
    );
    expect(tester.widget<RadioListTile<String>>(sms).onChanged, isNotNull);
  }
  if (!api.smsAvailable) {
    expect(find.text('SMS delivery is unavailable for now.'), findsOneWidget);
    expect(tester.widget<RadioListTile<String>>(sms).onChanged, isNull);
  }
  await tester.tap(find.text('Send code'));
  await tester.pumpAndSettle();
  expect(
    api.initiatedBody?['invitationDeliveryChannel'],
    api.smsAvailable ? 'SMS' : 'EMAIL',
  );
  expect(api.initiatedBody?['dateOfBirth'], isNotEmpty);

  expect(find.text('SALARY PAYMENT ACCOUNT'), findsOneWidget);
  expect(find.text('Basic pay (GH¢) *'), findsNothing);
  expect(find.text('SSNIT number'), findsNothing);
  await tester.tap(find.byKey(const Key('staff-payment-bank')));
  await tester.pumpAndSettle();
  await tester.enterText(_field('Bank name *'), 'GCB Bank');
  await tester.enterText(_field('Account name *'), 'Sena Owusu');
  await tester.enterText(_field('Account number *'), '1234567890');
  await tester.enterText(_field('Confirm account number *'), '1234567890');
  await tester.ensureVisible(find.text('Continue'));
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();

  expect(api.savedPaymentAccount?['paymentMethod'], 'BANK');
  expect(api.savedPaymentAccount?['accountNumber'], '1234567890');
  expect(find.text('RESUME DOCUMENT'), findsOneWidget);

  const picker = MethodChannel('miguelruivo.flutter.plugins.filepicker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    picker,
    (_) async => [
      {
        'name': 'sample.pdf',
        'size': 4,
        'bytes': Uint8List.fromList([1, 2, 3, 4]),
      },
    ],
  );
  addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
  await tester.tap(find.text('Choose file'));
  await tester.pumpAndSettle();
  expect(find.text('sample.pdf'), findsOneWidget);
  await tester.tap(find.byTooltip('Remove resume'));
  await tester.pumpAndSettle();
  expect(find.text('sample.pdf'), findsNothing);
  expect(find.text('Choose file'), findsOneWidget);
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  expect(
    find.text('Upload the staff resume before continuing.'),
    findsOneWidget,
  );

  await tester.tap(find.text('Choose file'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

class _FakeStaffApi extends StaffApiClient {
  _FakeStaffApi({this.smsAvailable = false, this.smsRoutedToTestEmail = false})
    : super(
        accessToken: 'token',
        client: MockClient((_) async => throw UnimplementedError()),
      );

  Map<String, dynamic>? savedPaymentAccount;
  Map<String, dynamic>? initiatedBody;
  final bool smsAvailable;
  final bool smsRoutedToTestEmail;
  final savedReferences = <Map<String, dynamic>>[];
  int referenceBatchCalls = 0;

  @override
  Future<List<StaffUserRecord>> getSchoolStaffUsers({
    required String customSchoolId,
    int page = 0,
    int size = 100,
  }) async => const [];

  @override
  Future<List<StaffProfileRecord>> getSchoolStaffProfiles(
    String customSchoolId,
  ) async => const [];

  @override
  Future<Map<String, List<String>>> getStaffAssignments(
    String customSchoolId,
  ) async => const {};

  @override
  Future<List<StaffLookupOption>> getDepartments(String customSchoolId) async =>
      const [StaffLookupOption(id: '1', name: 'Teaching')];

  @override
  Future<List<StaffJobTitleOption>> getJobTitles(String customSchoolId) async =>
      const [
        StaffJobTitleOption(
          id: '1',
          name: 'Teacher',
          authorityName: 'Teacher',
          baseRole: 'TEACHER',
        ),
      ];

  @override
  Future<StaffInvitationDeliveryOptions> invitationDeliveryOptions({
    required String customSchoolId,
    String? invitationToken,
  }) async => StaffInvitationDeliveryOptions(
    smsAvailable: smsAvailable,
    smsRoutedToTestEmail: smsRoutedToTestEmail,
  );

  @override
  Future<StaffOnboardingResult> initiateOnboarding({
    required Map<String, dynamic> body,
  }) async {
    initiatedBody = body;
    return const StaffOnboardingResult(
      staffId: 'STAFF-1',
      invitationToken: 'invite-token',
      invitationStatus: 'PENDING',
      invitationMaskedPhone: '***4567',
      invitationDeliveryStatus: 'SENT',
    );
  }

  @override
  Future<void> savePaymentAccount({
    required String customSchoolId,
    required String staffId,
    required Map<String, dynamic> body,
  }) async {
    savedPaymentAccount = body;
  }

  @override
  Future<void> uploadResume({
    required String customSchoolId,
    required String staffId,
    required List<int> bytes,
    required String fileName,
  }) async {}

  @override
  Future<void> saveOnboardingEmploymentReferences({
    required String staffId,
    required List<Map<String, dynamic>> references,
  }) async {
    referenceBatchCalls++;
    expect(staffId, 'STAFF-1');
    savedReferences.addAll(references);
  }
}
