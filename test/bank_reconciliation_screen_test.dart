import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/expenses/data/finance_api_client.dart';
import 'package:school_management_app/src/expenses/presentation/bank_reconciliation_screen.dart';

void main() {
  testWidgets(
    'daily completion waits for every row and locks the note and files',
    (tester) async {
      final api = FinanceApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          expect(request.method, 'GET');
          return http.Response(
            jsonEncode({
              'data': {
                'accounts': [
                  {
                    'kind': 'BANK',
                    'status': 'APPROVED',
                    'label': 'GCB',
                    'accountName': 'Operating',
                  },
                  {
                    'kind': 'BANK',
                    'status': 'APPROVED',
                    'label': 'Fidelity',
                    'accountName': 'Savings',
                  },
                ],
              },
            }),
            200,
          );
        }),
      );
      final files = <PlatformFile?>[
        null,
        PlatformFile(name: 'empty.pdf', size: 0, bytes: Uint8List(0)),
        PlatformFile(name: 'operating.pdf', size: 1, bytes: Uint8List(1)),
        PlatformFile(name: 'savings.pdf', size: 1, bytes: Uint8List(1)),
      ];
      final complete = find.text('Complete bank reconciliation for today');
      bool canComplete() =>
          tester
              .widget<FilledButton>(
                find.ancestor(
                  of: complete,
                  matching: find.byWidgetPredicate((widget) => widget is FilledButton),
                ),
              )
              .onPressed !=
          null;
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BankReconciliationScreen(
              schoolId: 'TEST',
              api: api,
              pickStatement: () async => files.removeAt(0),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(canComplete(), isFalse);
      await tap(find.byType(EditableText).first);
      await tap(find.text('Operating · GCB'));
      final upload = find.text('Upload reconciliation statement');
      await tap(upload);
      expect(canComplete(), isFalse);
      await tap(upload);
      expect(
        find.textContaining('Could not read the statement'),
        findsOneWidget,
      );
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(canComplete(), isFalse);
      await tap(upload);
      expect(canComplete(), isTrue);
      await tap(find.text('Add statement'));
      expect(canComplete(), isFalse);
      await tap(find.byType(EditableText).first);
      expect(find.text('Operating · GCB'), findsOneWidget);
      await tap(find.text('Savings · Fidelity'));
      await tap(upload);
      await tester.enterText(
        find.byType(TextField).last,
        'Follow up on a charge.',
      );
      await tester.pumpAndSettle();
      expect(canComplete(), isTrue);
      await tap(complete);
      expect(
        find.textContaining('Bank reconciliation completed on'),
        findsOneWidget,
      );
      expect(find.text('operating.pdf'), findsOneWidget);
      expect(find.text('savings.pdf'), findsOneWidget);
      expect(find.text('Follow up on a charge.'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).last).readOnly,
        isTrue,
      );
      expect(find.text('Add statement'), findsNothing);
      expect(find.byTooltip('Remove statement'), findsNothing);
      expect(complete, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('statements stay with their accounts and never leave the page', (
    tester,
  ) async {
    final requests = <String>[];
    final client = MockClient((request) async {
      requests.add(request.method);
      return http.Response(
        jsonEncode({
          'data': {
            'accounts': [
              {
                'kind': 'MOMO',
                'status': 'APPROVED',
                'label': 'MTN · •••• 1234',
              },
              {
                'kind': 'BANK',
                'status': 'PENDING_APPROVAL',
                'label': 'Pending',
              },
            ],
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final files = ['wallet.pdf', 'bank.pdf', 'updated.pdf'];
    final screen = BankReconciliationScreen(
      schoolId: 'TEST',
      api: FinanceApiClient(accessToken: 'test', client: client),
      pickStatement: () async =>
          PlatformFile(name: files.removeAt(0), size: 1, bytes: Uint8List(1)),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
    await tester.pumpAndSettle();
    final search = find.byType(EditableText).first;
    await tester.tap(search);
    await tester.enterText(search, '1234');
    await tester.pumpAndSettle();
    await tap('MTN · •••• 1234');
    await tap('Upload reconciliation statement');
    await tap('Add statement');
    expect(find.text('wallet.pdf'), findsOneWidget);
    await tester.tap(search);
    await tester.enterText(search, 'GCB');
    await tester.pumpAndSettle();
    await tap('Add new account');
    await tester.enterText(find.byType(TextFormField).at(0), 'Operating');
    await tester.enterText(find.byType(TextFormField).at(1), '0123456789');
    final bank = find
        .descendant(
          of: find.byType(Dialog),
          matching: find.byType(EditableText),
        )
        .last;
    await tester.tap(bank);
    await tester.enterText(bank, 'GCB');
    await tester.pumpAndSettle();
    await tap('GCB Bank Plc');
    await tap('Save');
    expect(find.text('Operating · GCB Bank Plc · •••• 6789'), findsOneWidget);
    await tap('Upload reconciliation statement');
    await tap('Replace reconciliation statement');
    expect(find.text('wallet.pdf'), findsOneWidget);
    expect(find.text('bank.pdf'), findsNothing);
    expect(find.text('updated.pdf'), findsOneWidget);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [1280.0, 390.0]) {
      tester.view.physicalSize = Size(width, 1000);
      await tester.pumpAndSettle();
      expect(find.text('wallet.pdf'), findsOneWidget);
      expect(find.text('updated.pdf'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tap('Add statement');
    await tester.tap(find.byType(EditableText).first);
    await tester.pumpAndSettle();
    expect(find.text('Add new account'), findsOneWidget);
    expect(find.text('MTN · •••• 1234'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove statement').first);
    await tester.pumpAndSettle();
    expect(find.text('wallet.pdf'), findsNothing);
    expect(find.text('updated.pdf'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).last,
      'Check the bank charges.',
    );
    await tester.pumpAndSettle();
    expect(requests, ['GET']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
    await tester.pumpAndSettle();
    expect(find.text('Check the bank charges.'), findsNothing);
    expect(find.text('wallet.pdf'), findsNothing);
    expect(find.text('updated.pdf'), findsNothing);
  });
}
