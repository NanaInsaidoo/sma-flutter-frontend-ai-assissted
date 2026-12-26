import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/expenses/data/finance_api_client.dart';
import 'package:school_management_app/src/expenses/presentation/shop_refund_register.dart';

void main() {
  for (final paidStatus in ['PARTIALLY_REFUNDED', 'REFUNDED']) {
    testWidgets(
      'Accounting records the already-paid approved shop refund once ($paidStatus)',
      (tester) async {
        final row = <String, dynamic>{
          'id': 70,
          'receiptReference': 'SHOP-TEST-70',
          'requisitionCode': 'REQ-SHOP-70',
          'buyerName': 'Frank Owusu',
          'approverName': 'Julis Attaka',
          'refundAmount': 9,
          'status': 'REFUND_PENDING',
          'refundStatus': 'REFUND_PENDING',
          'version': 1,
        };
        final paymentResponse = Completer<void>();
        Map<String, dynamic>? payment;
        int paymentCalls = 0;
        String? paymentPath;
        int pendingCount = -1;
        final api = FinanceApiClient(
          accessToken: 'test',
          client: MockClient((request) async {
            if (request.method == 'POST') {
              paymentPath = request.url.path;
              paymentCalls++;
              payment = jsonDecode(request.body) as Map<String, dynamic>;
              await paymentResponse.future;
              row.addAll({
                'status': 'COMPLETED',
                'refundStatus': paidStatus,
                'refundReference': payment!['reference'],
                'accountingBook': 'Main school account',
                'accountingPaymentDate': payment!['paymentDate'],
                'refundedByName': 'Bursar',
              });
              return http.Response(
                jsonEncode({'success': true, 'data': row}),
                200,
              );
            }
            expect(request.url.path, endsWith('/finance/shop-refunds'));
            return http.Response(
              jsonEncode({
                'success': true,
                'data': [row],
              }),
              200,
            );
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ShopRefundRegister(
                  api: api,
                  schoolId: 'SCH',
                  onPendingCountChanged: (value) => pendingCount = value,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(pendingCount, 1);
        expect(find.text('Refund pending'), findsOneWidget);
        final button = find.byKey(
          const ValueKey('accounting-pay-shop-refund-70'),
        );
        tester.widget<FilledButton>(button).onPressed!();
        tester.widget<FilledButton>(button).onPressed!();
        await tester.pumpAndSettle();
        expect(find.text('Record customer refund payment'), findsOneWidget);
        final submit = find.byKey(const ValueKey('accounting-refund-submit'));
        expect(tester.widget<FilledButton>(submit).onPressed, isNull);
        expect(find.text('Main school account'), findsOneWidget);
        expect(find.text('Requisition REQ-SHOP-70'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('accounting-refund-reference')),
          'VOUCHER-09',
        );
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const ValueKey('accounting-refund-reference')),
              )
              .controller!
              .text,
          'VOUCHER-09',
        );
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('accounting-refund-paid')),
            )
            .onChanged!(true);
        await tester.pumpAndSettle();
        final record = tester.widget<FilledButton>(submit).onPressed!;
        record();
        record();
        await tester.pump();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Recording…'), findsOneWidget);
        expect(paymentCalls, 1);
        paymentResponse.complete();
        await tester.pumpAndSettle();
        expect(find.text("Required"), findsNothing);
        expect(paymentPath, endsWith('/finance/shop-refunds/70/payment'));
        expect(paymentCalls, 1);
        expect(payment?['amount'], 9);
        expect(payment?['version'], 1);
        expect(payment?['reference'], 'VOUCHER-09');
        expect(payment?['method'], 'BANK_TRANSFER');
        expect(payment?.containsKey('accountingBook'), isFalse);
        expect(pendingCount, 0);
        expect(
          find.text(
            paidStatus == 'REFUNDED' ? 'Fully refunded' : 'Partially refunded',
          ),
          findsOneWidget,
        );
        expect(find.text('VOUCHER-09'), findsOneWidget);
        expect(button, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
