import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/shop/data/shop_api_client.dart';
import 'package:school_management_app/src/shop/presentation/school_shop_screen.dart';
import 'package:school_management_app/src/shop/presentation/shop_accounting_csv_export.dart';
import 'package:school_management_app/src/shop/presentation/shop_receipt_pdf.dart';

Future<void> openWorkspace(WidgetTester tester, String workspace) async {
  final choice = find.byKey(ValueKey('shop-open-$workspace-workspace'));
  if (choice.evaluate().isNotEmpty) {
    await tester.tap(choice);
    await tester.pumpAndSettle();
  } else {
    expect(
      find.text(workspace == 'manager' ? 'Shop Office' : 'Seller'),
      findsOneWidget,
    );
  }
}

void main() {
  test('accounting CSV formats backend dates for spreadsheet readers', () {
    expect(
      formatShopAccountingCsvDate([2026, 9, 4, 21, 59, 8, 133427000]),
      '04 Sep 2026 9:59 PM',
    );
    expect(
      formatShopAccountingCsvDate('2026-09-04T09:07:00'),
      '04 Sep 2026 9:07 AM',
    );
    expect(formatShopAccountingCsvDate('2026-09-04'), '04 Sep 2026');
    expect(formatShopAccountingCsvDate(null), '');
  });

  Widget appWith(
    Map<String, dynamic> context, {
    List<dynamic> consignments = const [],
    List<dynamic> receipts = const [],
    List<dynamic> purchases = const [],
    List<dynamic>? items,
    List<dynamic> Function()? readItems,
    List<dynamic>? sales,
    List<dynamic> auditEvents = const [],
    List<dynamic> shopRoles = const [],
    List<dynamic> inventoryAdjustments = const [],
    List<dynamic>? stockMovements,
    List<dynamic> customerReturns = const [],
    List<dynamic> replacementStock = const [],
    void Function(Map<String, dynamic>)? onReturnRequested,
    void Function(Map<String, dynamic>)? onRefundPaid,
    void Function(Map<String, dynamic>)? onReplacementReleased,
    List<dynamic> Function()? readCustomerReturns,
    List<dynamic> staffReturns = const [],
    List<dynamic> periodRecords = const [],
    List<dynamic> cashHandovers = const [],
    Map<String, dynamic>? report,
    void Function(Uri uri)? onReportDownload,
    void Function(Map<String, dynamic> input)? onItemSaved,
    String? itemSaveError,
    void Function(Map<String, dynamic> input)? onStockAdded,
    void Function(Map<String, dynamic> input)? onQuarantineTransfer,
    bool updateInventoryOnStockReceipt = false,
    void Function(Map<String, dynamic> input)? onStockIssued,
    void Function(Map<String, dynamic> input)? onStockIssueAnswered,
    void Function(Map<String, dynamic> input)? onSaleSaved,
    void Function(Map<String, dynamic> input)? onSellerChanged,
    void Function(Map<String, dynamic> input)? onReceiptRelease,
    void Function(Map<String, dynamic> input)? onStaffReturnReceived,
    bool receiptReleaseConflict = false,
    List<dynamic> studentDirectory = const [],
  }) {
    final itemRows =
        (items ??
                [
                  {
                    'id': 1,
                    'name': 'Exercise Book',
                    'displayName': 'Exercise Book · 80 pages',
                    'sku': 'EXB-80',
                    'category': 'Books',
                    'unitOfMeasure': 'book',
                    'costPrice': 6,
                    'sellingPrice': 8,
                    'margin': 2,
                    'centralQuantity': 12,
                    'availableQuantity': 12,
                    'totalOnHand': 12,
                    'unassignedQuantity': 12,
                    'heldQuantity': 0,
                    'totalReservedQuantity': 0,
                    'holders': [],
                    'lowStockThreshold': 3,
                    'lowStock': false,
                    'active': true,
                    'createdAt': '2026-09-01T10:00:00',
                    'version': 0,
                  },
                ])
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList();
    final adjustmentRows = inventoryAdjustments
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final movementRows =
        stockMovements ??
        [
          for (final purchase in purchases)
            {
              'id': purchase['id'],
              'entityType': 'STOCK_RECEIPT',
              'entityId': purchase['id'],
              'action': 'RECEIVED',
              'movement': 'Stock received',
              'effect': 'INCREASE',
              'details': '${purchase['supplier'] ?? 'Stock received'}',
              'recordedBy': purchase['buyerName'],
              'reference': 'STOCK_RECEIPT #${purchase['id']}',
              'occurredAt': purchase['purchaseDate'],
            },
        ];
    final shopRoleRows = shopRoles
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final customerReturnRows = customerReturns
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final staffReturnRows = staffReturns
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final receiptRows = receipts
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final consignmentRows = consignments
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final reportPayload =
        report ??
        {
          'schoolId': 'SCH-1',
          'schoolName': 'Test School',
          'from': '2026-08-05',
          'to': '2026-09-03',
          'termName': 'First Term',
          'termFrom': '2026-08-25',
          'termTo': '2026-12-11',
          'summary': {
            'transactions': 2,
            'grossSales': 40,
            'refunds': 8,
            'netSales': 32,
            'costOfSales': 20,
            'grossProfit': 12,
            'cashSales': 30,
            'momoSales': 10,
            'cashRefunds': 8,
            'momoRefunds': 0,
            'netCashSales': 22,
            'netMomoSales': 10,
            'confirmedRemittances': 20,
            'pendingRemittances': 0,
            'cashDifferences': -2,
            'momoDifferences': 0,
            'cashStillHeld': 22,
            'unitsSold': 5,
            'unitsReturned': 1,
            'returnRequests': 1,
            'pendingReturns': 0,
            'stockValue': 72,
            'centralUnits': 12,
            'staffHeldUnits': 4,
            'reservedUnits': 1,
            'quarantinedUnits': 2,
            'lowStockItems': 1,
          },
          'dailySales': [
            {
              'date': '2026-09-01',
              'transactions': 2,
              'units': 5,
              'grossSales': 40,
              'refunds': 8,
              'netSales': 32,
            },
          ],
          'accountingSales': [
            {
              'id': 30,
              'createdAt': '2026-09-01T09:30:00',
              'reference': 'SHOP-20260901-000001',
              'buyer': 'Kojo Mensah',
              'buyerType': 'STUDENT',
              'seller': 'Kofi Nketia',
              'paymentMethod': 'CASH',
              'status': 'COLLECTED',
              'units': 5,
              'gross': 40,
              'refund': 8,
              'net': 32,
              'costOfSales': 20,
              'grossProfit': 12,
            },
          ],
          'itemPerformance': [
            {
              'item': 'Exercise Book · 80 pages',
              'category': 'Books',
              'sold': 5,
              'returned': 1,
              'netUnits': 4,
              'netRevenue': 32,
            },
          ],
          'inventory': [
            {
              'id': 1,
              'item': 'Exercise Book · 80 pages',
              'central': 12,
              'withStaff': 4,
              'reserved': 1,
              'quarantined': 2,
              'available': 15,
              'totalOnHand': 18,
              'costValue': 72,
              'lowStock': false,
            },
          ],
          'inventoryAdjustments': [
            {
              'id': 9,
              'submittedAt': '2026-09-01T15:30:00',
              'decidedAt': '2026-09-01T16:00:00',
              'item': 'Exercise Book · 80 pages',
              'unit': 'book',
              'type': 'COUNT_CORRECTION',
              'currentQuantity': 13,
              'proposedQuantity': 12,
              'difference': -1,
              'unitCost': 6,
              'inventoryValueChange': -6,
              'status': 'APPROVED',
              'reason': 'One damaged book confirmed during count',
              'requester': 'Ama Admin',
              'approver': 'Yaw Asante',
            },
          ],
          'staffStock': [
            {
              'id': 1,
              'staff': 'Kofi Nketia',
              'item': 'Exercise Book · 80 pages',
              'held': 4,
              'reserved': 1,
              'available': 3,
              'cashExpected': 16,
            },
          ],
          'returns': [
            {
              'id': 1,
              'requestedAt': '2026-09-01T12:00:00',
              'receipt': 'SHOP-20260901-000001',
              'buyer': 'Kojo Mensah',
              'type': 'CUSTOMER_RETURN',
              'status': 'COMPLETED',
              'refund': 8,
              'refundMethod': 'CASH',
              'refundedAt': '2026-09-01T14:00:00',
              'requestedBy': 'Ama Admin',
              'items': 1,
            },
          ],
          'reconciliations': [
            {
              'id': 1,
              'cutoff': '2026-09-01T17:00:00',
              'decidedAt': '2026-09-01T18:00:00',
              'seller': 'Kofi Nketia',
              'counter': 'Ama Admin',
              'approver': 'Yaw Asante',
              'status': 'CLOSED_WITH_DIFFERENCES',
              'stockDifferenceLines': 1,
              'stockVarianceUnits': -1,
              'cashVariance': -2,
              'momoVariance': 0,
              'decisionNote': 'Confirmed after recount',
            },
          ],
          'remittances': [
            {
              'id': 1,
              'reference': 'REM-1',
              'createdAt': '2026-09-01T18:15:00',
              'confirmedAt': '2026-09-01T18:20:00',
              'sender': 'Kofi Nketia',
              'recipient': 'Ama Admin',
              'amount': 20,
              'status': 'CONFIRMED',
            },
          ],
          'cashHeld': [
            {'staffId': 1, 'person': 'Ama Admin', 'amount': 20},
            {'staffId': 2, 'person': 'Kofi Nketia', 'amount': 2},
          ],
        };
    final client = MockClient((request) async {
      final path = request.url.path;
      dynamic body;
      if (path.endsWith('/context')) {
        final currentSeller = shopRoleRows.where(
          (role) =>
              role['userId'] == context['currentUserId'] &&
              role['roleCode'] == 'SELLER',
        );
        final currentCashier = shopRoleRows.where(
          (role) =>
              role['userId'] == context['currentUserId'] &&
              role['roleCode'] == 'CASHIER',
        );
        body = {
          ...context,
          if (currentSeller.isNotEmpty)
            'canSell': currentSeller.first['active'] == true,
          if (currentCashier.isNotEmpty)
            'canSellAnyStock': currentCashier.first['active'] == true,
        };
      } else if (path.endsWith('/dashboard')) {
        body = {
          'centralAvailable': 12,
          'reserved': 1,
          'revenue': 40,
          'profit': 10,
          'pendingPickups': receiptRows
              .where(
                (row) => const {
                  'PENDING_COLLECTION',
                  'PENDING_PICKUP',
                }.contains(row['status']),
              )
              .length,
          'lowStock': 0,
          'flaggedReconciliations': 0,
          'lowStockItems': [],
          'topItems': [],
          'sellerLiability': [],
        };
      } else if (path.endsWith('/students')) {
        body = studentDirectory;
      } else if (path.endsWith('/reports/summary.pdf')) {
        onReportDownload?.call(request.url);
        return http.Response.bytes(
          utf8.encode('%PDF-1.7 test'),
          200,
          headers: {'content-type': 'application/pdf'},
        );
      } else if (path.endsWith('/reports/summary')) {
        body = reportPayload;
      } else if (request.method == 'PUT' && path.endsWith('/selling-price')) {
        final id = int.parse(path.split('/')[path.split('/').length - 2]);
        final update = Map<String, dynamic>.from(jsonDecode(request.body));
        final item = itemRows.firstWhere((row) => row['id'] == id);
        item['sellingPrice'] = update['sellingPrice'];
        item['version'] = ((item['version'] as num?)?.toInt() ?? 0) + 1;
        body = item;
      } else if (request.method == 'PUT' && path.contains('/items/')) {
        final id = int.parse(path.split('/').last);
        final update = Map<String, dynamic>.from(jsonDecode(request.body));
        final index = itemRows.indexWhere((row) => row['id'] == id);
        itemRows[index] = {
          ...itemRows[index],
          ...update,
          'id': id,
          'displayName': update['variantLabel'] == null
              ? update['name']
              : '${update['name']} · ${update['variantLabel']}',
          'version': ((itemRows[index]['version'] as num?)?.toInt() ?? 0) + 1,
        };
        body = itemRows[index];
      } else if (path.endsWith('/items') && request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onItemSaved?.call(input);
        if (itemSaveError != null) {
          return http.Response(
            jsonEncode({'message': itemSaveError}),
            409,
            headers: {'content-type': 'application/json'},
          );
        }
        body = {
          'id': 99,
          ...input,
          'costPrice': 0,
          'sellingPrice': 0,
          'centralQuantity': 0,
          'availableQuantity': 0,
          'version': 0,
        };
      } else if (path.endsWith('/items')) {
        body = readItems?.call() ?? itemRows;
      } else if (path.contains('/quarantine/') &&
          path.endsWith('/transfer') &&
          request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onQuarantineTransfer?.call(input);
        final id = int.parse(path.split('/')[path.split('/').length - 2]);
        final source = itemRows.firstWhere((row) => row['id'] == id);
        final quantity = input['quantity'] as int;
        Map<String, dynamic> destination = source;
        final central = (source['centralQuantity'] as num? ?? 0).toInt();
        final held = (source['quarantinedQuantity'] as num? ?? 0).toInt();
        if (input['action'] == 'QUARANTINE') {
          source['centralQuantity'] = central - quantity;
          source['quarantinedQuantity'] = held + quantity;
          source['availableQuantity'] =
              (source['availableQuantity'] as num? ?? 0) - quantity;
        } else {
          source['quarantinedQuantity'] = held - quantity;
          final price = input['sellingPrice'] as num;
          if (price == source['sellingPrice']) {
            source['centralQuantity'] = central + quantity;
            source['availableQuantity'] =
                (source['availableQuantity'] as num? ?? 0) + quantity;
          } else {
            destination = {
              ...source,
              'id': 100 + itemRows.length,
              'parentItemId': id,
              'displayName':
                  "${source['displayName']} · Resale GHS ${price.toStringAsFixed(2)}",
              'sellingPrice': price,
              'centralQuantity': quantity,
              'quarantinedQuantity': 0,
              'availableQuantity': quantity,
              'unassignedQuantity': quantity,
              'totalOnHand': quantity,
              'schoolAvailableQuantity': quantity,
              'hasStockHistory': true,
              'version': 0,
            };
            itemRows.add(destination);
          }
        }
        source['unassignedQuantity'] = source['centralQuantity'];
        source['schoolAvailableQuantity'] = source['availableQuantity'];
        source['totalOnHand'] =
            (source['centralQuantity'] as num) +
            (source['quarantinedQuantity'] as num);
        source['version'] = ((source['version'] as num?) ?? 0) + 1;
        body = {
          'source': source,
          'destination': destination,
          'quantity': quantity,
          'action': input['action'],
        };
      } else if (path.endsWith('/stock') && request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onStockAdded?.call(input);
        if (updateInventoryOnStockReceipt) {
          for (final line in input['lines'] as List) {
            final item = itemRows.firstWhere(
              (row) => row['id'] == line['itemId'],
            );
            final received = line['quantity'] as int;
            for (final field in [
              'centralQuantity',
              'availableQuantity',
              'totalOnHand',
              'unassignedQuantity',
              'schoolAvailableQuantity',
            ]) {
              item[field] = (item[field] as int? ?? 0) + received;
            }
            item['hasStockHistory'] = true;
            item['lowStock'] =
                item['schoolAvailableQuantity'] <= item['lowStockThreshold'];
          }
        }
        body = {'id': 99, ...input};
      } else if (path.endsWith('/purchases')) {
        body = purchases;
      } else if (path.endsWith('/inventory-adjustments') &&
          request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        final item = itemRows.firstWhere((row) => row['id'] == input['itemId']);
        final approver = (context['inventoryApprovers'] as List).firstWhere(
          (row) => row['id'] == input['approverId'],
        );
        final row = <String, dynamic>{
          'id': adjustmentRows.length + 1,
          ...input,
          'itemName': item['displayName'],
          'unitOfMeasure': item['unitOfMeasure'],
          'currentQuantity': item['unassignedQuantity'],
          'change':
              (input['proposedQuantity'] as int) -
              (item['unassignedQuantity'] as int),
          'requesterId': context['currentUserId'],
          'requesterName': context['currentUserName'],
          'approverName': approver['name'],
          'status': 'PENDING_APPROVAL',
          'submittedAt': [2026, 9, 2, 11, 30, 0],
          'version': 0,
        };
        adjustmentRows.insert(0, row);
        body = row;
      } else if (path.endsWith('/inventory-adjustments')) {
        body = adjustmentRows;
      } else if (path.endsWith('/stock-movements')) {
        body = movementRows;
      } else if (path.endsWith('/staff-returns')) {
        body = staffReturnRows;
      } else if (path.contains('/staff-returns/') &&
          path.endsWith('/receive')) {
        final id = int.parse(path.split('/')[path.split('/').length - 2]);
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        final row = staffReturnRows.firstWhere((value) => value['id'] == id);
        onStaffReturnReceived?.call(input);
        if (input['action'] == 'RECEIVE' &&
            (input['receivedQuantity'] != row['requestedQuantity'] ||
                input['itemsInRecipientPossession'] != true)) {
          return http.Response(
            jsonEncode({'message': 'Received quantity must match exactly'}),
            400,
          );
        }
        row.addAll({
          'status': input['action'] == 'REJECT' ? 'REJECTED' : 'COMPLETED',
          'receivedQuantity': input['receivedQuantity'],
          'condition': input['condition'],
          'receivedByName': context['currentUserName'],
          'version': ((row['version'] as num?)?.toInt() ?? 0) + 1,
        });
        body = row;
      } else if (path.endsWith('/returns/replacement-stock')) {
        body = replacementStock;
      } else if (path.endsWith('/returns') && request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onReturnRequested?.call(input);
        final receipt = receiptRows.cast<Map<String, dynamic>?>().firstWhere(
          (row) => row?['sale']?['id'] == input['saleId'],
          orElse: () => null,
        );
        final sale =
            (sales ?? const []).cast<Map<String, dynamic>?>().firstWhere(
              (value) => value?['id'] == input['saleId'],
              orElse: () => null,
            ) ??
            {
              ...Map<String, dynamic>.from(receipt!['sale'] as Map),
              'receiptReference': receipt['reference'],
            };
        final approver = (context['returnApprovers'] as List).firstWhere(
          (value) => value['id'] == input['approverId'],
        );
        final row = <String, dynamic>{
          'id': customerReturnRows.length + 1,
          'saleId': sale['id'],
          'receiptReference': sale['receiptReference'] ?? 'SHOP-TEST',
          'buyerName': sale['studentName'] ?? sale['buyerName'],
          'requestType': 'CUSTOMER_RETURN',
          'outcome': input['outcome'],
          'replacementHolderId': input['replacementHolderId'],
          'status': 'PENDING_APPROVAL',
          'reason': input['reason'],
          'requestedBy': context['currentUserId'],
          'requestedByName': context['currentUserName'],
          'approverId': approver['id'],
          'approverName': approver['name'],
          'requestedAt': [2026, 9, 3, 10, 0, 0],
          'refundAmount': input['outcome'] == 'REFUND' ? 8 : 0,
          'version': 0,
          'lines': input['lines'],
        };
        customerReturnRows.insert(0, row);
        if (receipt != null) {
          for (final returned in input['lines'] as List) {
            final line = (receipt['sale']['lines'] as List).firstWhere(
              (line) => line['id'] == returned['saleLineId'],
            );
            line['returnableQuantity'] =
                (line['returnableQuantity'] as int? ?? 0) -
                (returned['quantity'] as int);
          }
        }
        body = row;
      } else if (path.endsWith('/returns')) {
        body = readCustomerReturns?.call() ?? customerReturnRows;
      } else if (path.contains('/returns/') && path.endsWith('/decision')) {
        final id = int.parse(path.split('/')[path.split('/').length - 2]);
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        final row = customerReturnRows.firstWhere((value) => value['id'] == id);
        row['status'] = input['action'] == 'APPROVE'
            ? 'REFUND_PENDING'
            : 'REJECTED';
        if (row['status'] == 'REFUND_PENDING') {
          row['requisitionCode'] = 'REQ-SHOP-$id';
        }
        row['version'] = ((row['version'] as num?)?.toInt() ?? 0) + 1;
        body = row;
      } else if (path.contains('/finance/shop-refunds/') &&
          path.endsWith('/payment')) {
        final id = int.parse(path.split('/')[path.split('/').length - 2]);
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onRefundPaid?.call(input);
        final row = customerReturnRows.firstWhere((value) => value['id'] == id);
        row.addAll({'status': 'COMPLETED', 'refundStatus': 'REFUNDED'});
        body = {'success': true, 'data': row};
      } else if (path.contains('/returns/') &&
          path.endsWith('/release-replacement')) {
        final id = int.parse(path.split('/')[path.split('/').length - 2]);
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onReplacementReleased?.call(input);
        final row = customerReturnRows.firstWhere((value) => value['id'] == id);
        row['status'] = 'COMPLETED';
        row['replacementReleasedAt'] = '2026-12-21T21:00:00';
        body = row;
      } else if (path.contains('/returns/') && path.endsWith('/refund')) {
        final id = int.parse(path.split('/')[path.split('/').length - 2]);
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        final row = customerReturnRows.firstWhere((value) => value['id'] == id);
        row.addAll({
          'status': 'COMPLETED',
          'refundMethod': input['method'],
          'refundReference': input['reference'],
          'refundedByName': context['currentUserName'],
          'version': ((row['version'] as num?)?.toInt() ?? 0) + 1,
        });
        body = row;
      } else if (path.endsWith('/cancellation-requests') &&
          request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        final reference = path.split('/')[path.split('/').length - 2];
        final receipt = receipts.firstWhere(
          (value) => value['reference'] == reference,
        );
        final approver = (context['returnApprovers'] as List).firstWhere(
          (value) => value['id'] == input['approverId'],
        );
        final row = <String, dynamic>{
          'id': customerReturnRows.length + 1,
          'saleId': receipt['sale']['id'] ?? 1,
          'receiptReference': reference,
          'buyerName': receipt['sale']['buyerName'] ?? 'Buyer',
          'requestType': 'UNCOLLECTED_CANCELLATION',
          'status': 'PENDING_APPROVAL',
          'reason': input['reason'],
          'requestedBy': context['currentUserId'],
          'requestedByName': context['currentUserName'],
          'approverId': approver['id'],
          'approverName': approver['name'],
          'requestedAt': [2026, 9, 3, 10, 0, 0],
          'refundAmount': receipt['sale']['totalAmount'],
          'version': 0,
          'lines': receipt['sale']['lines'],
        };
        customerReturnRows.insert(0, row);
        body = row;
      } else if (path.endsWith('/sales/consignment') &&
          request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onSaleSaved?.call(input);
        body = {'reference': 'SHOP-TEST-1', 'status': 'COLLECTED'};
      } else if (path.endsWith('/redeem') && request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onReceiptRelease?.call(input);
        final reference = path.split('/')[path.split('/').length - 2];
        final row = receiptRows.firstWhere(
          (row) => row['reference'] == reference,
        );
        row['status'] = 'COLLECTED';
        row['version'] = (row['version'] as num? ?? 0) + 1;
        row['redeemedAt'] = '2026-12-21T12:48:23';
        row['redeemedBy'] = context['currentUserId'];
        row['redeemedByName'] = context['currentUserName'];
        if (receiptReleaseConflict) {
          return http.Response(
            jsonEncode({
              'message': 'This receipt changed. Refresh and try again',
            }),
            409,
          );
        }
        body = row;
      } else if (path.endsWith('/receipts') && request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onSaleSaved?.call(input);
        body = {
          'reference': 'SHOP-TEST-1',
          'pickupToken': '123456',
          'status': 'PENDING_COLLECTION',
        };
      } else if (path.endsWith('/sales')) {
        body =
            sales ??
            [
              for (final receipt in receiptRows)
                {
                  ...Map<String, dynamic>.from(receipt['sale'] as Map),
                  'receiptReference': receipt['reference'],
                  'createdAt': receipt['issuedAt'],
                  'status': receipt['status'],
                  'processedByName': receipt['cashierName'],
                  'processedBy':
                      receipt['cashierId'] ?? receipt['sale']['processedBy'],
                },
            ];
      } else if (path.endsWith('/roles') && request.method == 'PUT') {
        final changes = (jsonDecode(request.body) as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList();
        for (final change in changes) {
          onSellerChanged?.call(change);
          final index = shopRoleRows.indexWhere(
            (row) =>
                row['userId'] == change['userId'] &&
                row['roleCode'] == change['roleCode'],
          );
          final staff = (context['staff'] as List? ?? const []).cast<Map>();
          final person = staff.cast<Map<String, dynamic>>().firstWhere(
            (row) => row['id'] == change['userId'],
          );
          final updated = <String, dynamic>{
            if (index >= 0) ...shopRoleRows[index],
            'id': index >= 0
                ? shopRoleRows[index]['id']
                : 100 + shopRoleRows.length,
            'userId': change['userId'],
            'userName': person['name'],
            'roleCode': change['roleCode'],
            'active': change['active'],
          };
          if (index >= 0) {
            shopRoleRows[index] = updated;
          } else {
            shopRoleRows.add(updated);
          }
        }
        body = shopRoleRows;
      } else if (path.endsWith('/roles')) {
        body = shopRoleRows;
      } else if (path.endsWith('/period-reconciliations')) {
        body = periodRecords;
      } else if (path.endsWith('/cash-handovers')) {
        body = cashHandovers;
      } else if (path.endsWith('/reconciliations')) {
        body = [];
      } else if (path.endsWith('/audit/history')) {
        body = {
          'content': auditEvents,
          'totalElements': auditEvents.length,
          'totalPages': 1,
        };
      } else if (path.endsWith('/audit')) {
        body = auditEvents;
      } else if (path.endsWith('/custody/available')) {
        body = consignmentRows;
      } else if (path.contains('/consignments/') &&
          path.endsWith('/acceptance')) {
        final id = int.parse(path.split('/')[path.split('/').length - 2]);
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onStockIssueAnswered?.call(input);
        final row = consignmentRows.firstWhere((value) => value['id'] == id);
        if (input['action'] == 'ACCEPT' &&
            input['receivedQuantity'] == row['assignedQuantity'] &&
            input['itemsInRecipientPossession'] == true) {
          row['status'] = 'ACTIVE';
          row['availableQuantity'] = row['assignedQuantity'];
        }
        body = row;
      } else if (path.endsWith('/consignments') && request.method == 'POST') {
        final input = Map<String, dynamic>.from(jsonDecode(request.body));
        onStockIssued?.call(input);
        body = {'id': 90, ...input, 'status': 'PENDING_ACCEPTANCE'};
      } else if (path.endsWith('/consignments')) {
        body = consignmentRows;
      } else if (path.endsWith('/receipts/released')) {
        body = receiptRows
            .where(
              (row) =>
                  (row['redeemedAt'] != null ||
                      const {
                        'COLLECTED',
                        'REDEEMED',
                      }.contains(row['status'])) &&
                  (row['redeemedBy'] == context['currentUserId'] ||
                      (row['redeemedBy'] == null &&
                          row['custodianId'] == context['currentUserId'])),
            )
            .map((row) => Map<String, dynamic>.from(row)..remove('pickupToken'))
            .toList();
      } else if (path.endsWith('/receipts')) {
        body = receiptRows;
      } else {
        return http.Response(jsonEncode({'message': 'unexpected $path'}), 404);
      }
      return http.Response(
        jsonEncode(body),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    return MaterialApp(
      home: Scaffold(
        body: SchoolShopScreen(
          api: ShopApiClient(
            schoolId: 'SCH-1',
            accessToken: 'test',
            client: client,
          ),
        ),
      ),
    );
  }

  testWidgets(
    'administrator works as a seller only in the personal workspace',
    (tester) async {
      final changes = <Map<String, dynamic>>[];
      final periods = <Map<String, dynamic>>[
        for (final id in [1, 2])
          {
            'id': id,
            'staffId': id,
            'staffName': id == 1 ? 'My Count' : 'Other Count',
            'status': id == 1 ? 'AWAITING_SELLER_ACK' : 'REQUESTED',
          },
      ];

      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 1,
            'currentUserName': 'Ama Admin',
            'isAdmin': true,
            'canBuy': true,
            'canConsign': true,
            'canManageRoles': true,
            'canSell': false,
            'canTakePayment': true,
            'canRelease': true,
            'canHoldStock': true,
            'staff': [
              {'id': 1, 'name': 'Ama Admin', 'schoolRole': 'ADMINISTRATOR'},
              {'id': 2, 'name': 'Other Seller', 'schoolRole': 'CLASS_TEACHER'},
            ],
          },
          consignments: [
            for (final id in [1, 2])
              {
                'id': id,
                'holderId': id,
                'sellerId': id,
                'sellerName': id == 1 ? 'Ama Admin' : 'Other Seller',
                'itemId': 1,
                'itemName': id == 1 ? 'My Books' : 'Other Books',
                'status': 'ACTIVE',
                'assignedQuantity': 4,
                'soldQuantity': 0,
                'availableQuantity': 4,
                'sellingPrice': 8,
              },
            for (final id in [1, 2])
              {
                'id': id + 10,
                'holderId': id,
                'sellerId': id,
                'sellerName': id == 1 ? 'Ama Admin' : 'Other Seller',
                'itemId': 1,
                'itemName': 'Pending Books $id',
                'status': 'PENDING_ACCEPTANCE',
                'assignedQuantity': 10,
                'soldQuantity': 0,
                'availableQuantity': 0,
                'sellingPrice': 8,
              },
          ],
          receipts: [
            for (final id in [1, 2])
              {
                'id': id + 20,
                'reference': 'COLLECTION-$id',
                'cashierId': id,
                'custodianId': id,
                'status': 'PENDING_COLLECTION',
                'sale': {
                  'id': id + 20,
                  'processedBy': id,
                  'lines': [
                    {'quantity': 10},
                  ],
                },
              },
          ],
          sales: [
            for (final id in [1, 2])
              {
                'id': id,
                'buyerName': id == 1 ? 'My Customer' : 'Other Customer',
                'processedBy': id,
                'processedByName': id == 1 ? 'Ama Admin' : 'Other Seller',
                'createdAt': '2026-09-01T10:30:00',
                'status': 'COLLECTED',
                'modelType': 'IMMEDIATE_RELEASE',
                'paymentMethod': 'CASH',
                'totalAmount': id == 1 ? 8 : 30,
                'lines': [],
              },
          ],
          periodRecords: periods,
          cashHandovers: [
            for (final id in [1, 2])
              {
                'id': id,
                'senderId': id,
                'senderName': id == 1 ? 'My Remittance' : 'Other Remittance',
                'recipientId': 3,
                'recipientName': 'Treasurer',
                'amount': 8,
                'status': 'PENDING_RECEIPT',
              },
          ],
          customerReturns: [
            {
              'id': 1,
              'saleId': 1,
              'requestedBy': 1,
              'status': 'PENDING_APPROVAL',
            },
            {
              'id': 2,
              'saleId': 2,
              'requestedBy': 2,
              'status': 'REFUND_PENDING',
            },
          ],
          onSellerChanged: changes.add,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shop-open-manager-workspace')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('shop-open-seller-workspace')),
        findsOneWidget,
      );

      Future<void> tab(String label) async {
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
            .onSelected!(true);
        await tester.pumpAndSettle();
      }

      await openWorkspace(tester, 'seller');
      expect(find.text('Seller access required to make sales'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Items for sale'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'My returns (1)'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'My stock (1)'), findsOneWidget);
      expect(
        find.widgetWithText(ChoiceChip, 'Sales & receipts (1)'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(ChoiceChip, 'Release goods (1)'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(ChoiceChip, 'My cash remittances (1)'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(ChoiceChip, 'My reconciliation (1)'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ChoiceChip, 'Inventory'), findsNothing);
      await tab('Sales & receipts (1)');
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('shop-sell-immediate')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('shop-sell-collection')),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(find.byKey(const ValueKey('shop-switch-workspace')));
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      expect(find.widgetWithText(ChoiceChip, 'Sell items'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Items for sale'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Inventory'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Returns (2)'), findsOneWidget);
      expect(
        find.widgetWithText(ChoiceChip, 'Stock handovers (2)'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ChoiceChip, 'Sales (2)'), findsOneWidget);
      expect(
        find.widgetWithText(ChoiceChip, 'Cash remittances (2)'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(ChoiceChip, 'Reconciliation (2)'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shop-tab-release')), findsNothing);
      await tab('Sales (2)');
      expect(find.text('My Customer'), findsOneWidget);
      expect(find.text('Other Customer'), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-receive-payment')), findsNothing);
      await tab('Stock handovers (2)');
      expect(find.text('My Books'), findsOneWidget);
      expect(find.text('Other Books'), findsOneWidget);
      expect(find.text('Return'), findsNothing);
      await tab('Shop staff');
      final editAdmin = find.byKey(const ValueKey('shop-edit-permissions-1'));
      await tester.ensureVisible(editAdmin);
      await tester.pumpAndSettle();
      await tester.tap(editAdmin);
      await tester.pumpAndSettle();
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('shop-staff-seller-mode')),
          )
          .onChanged!('SELLER');
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('shop-save-staff-permissions')),
      );
      await tester.pumpAndSettle();
      expect(changes.single, {
        'userId': 1,
        'roleCode': 'SELLER',
        'active': true,
      });

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('shop-switch-workspace')),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-switch-workspace')));
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'seller');
      expect(find.text('Seller access required to make sales'), findsNothing);
      await tab('My stock (1)');
      expect(find.text('My Books'), findsOneWidget);
      expect(find.text('Other Books'), findsNothing);
      expect(find.text('Prepare handover'), findsNothing);
      expect(find.byKey(const ValueKey('shop-seller-scope-bar')), findsNothing);
      await tab('Sales & receipts (1)');
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('shop-sell-immediate')),
            )
            .onPressed,
        isNull,
      );
      expect(
        find.text('Complete the reconciliation before making sales.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shop-tab-sell')), findsNothing);
      expect(
        find.byKey(const ValueKey('shop-sell-collection')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shop-receive-payment')), findsNothing);
      expect(find.text('My Customer'), findsOneWidget);
      expect(find.text('Other Customer'), findsNothing);
      expect(find.text('Sale profit'), findsNothing);
      expect(
        find.text('Pending collections outside this period'),
        findsOneWidget,
      );
      expect(find.text('COLLECTION-1'), findsOneWidget);
      expect(find.text('COLLECTION-2'), findsNothing);
      await tab('My cash remittances (1)');
      expect(find.byKey(const ValueKey('shop-remit-cash')), findsOneWidget);
      expect(find.text('My Remittance'), findsOneWidget);
      expect(find.text('Other Remittance'), findsNothing);
      await tab('My reconciliation (1)');
      expect(
        find.byKey(const ValueKey('shop-start-reconciliation')),
        findsNothing,
      );
      expect(find.text('My Count'), findsOneWidget);
      expect(find.text('Other Count'), findsNothing);
      periods.first['status'] = 'CLOSED_BALANCED';

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('shop-switch-workspace')),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-switch-workspace')));
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      await tab('Shop staff');
      await tester.ensureVisible(editAdmin);
      await tester.pumpAndSettle();
      await tester.tap(editAdmin);
      await tester.pumpAndSettle();
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('shop-staff-cashier-permission')),
          )
          .onChanged!(true);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('shop-save-staff-permissions')),
      );
      await tester.pumpAndSettle();
      expect(changes.last, {
        'userId': 1,
        'roleCode': 'CASHIER',
        'active': true,
      });
      expect(
        find.byKey(const ValueKey('shop-edit-permissions-1')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('shop-switch-workspace')),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-switch-workspace')));
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'seller');
      await tab('Sales & receipts (1)');
      await tester.ensureVisible(
        find.byKey(const ValueKey('shop-sell-collection')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-sell-collection')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shop-sale-item-search-0')),
        'Books',
      );
      await tester.pumpAndSettle();
      expect(find.text('My Books'), findsOneWidget);
      expect(find.text('Other Books'), findsNothing);
      Navigator.of(tester.element(find.byType(AlertDialog).last)).pop();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('shop-switch-workspace')),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-switch-workspace')));
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      expect(find.byKey(const ValueKey('shop-tab-sell')), findsNothing);
      await tab('Sales (2)');
      expect(find.byKey(const ValueKey('shop-sell-immediate')), findsNothing);
      expect(find.byKey(const ValueKey('shop-sell-collection')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('shop-receive-payment')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('shop-receive-payment')),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shop-sale-item-search-0')),
        'Other Books',
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('shop-sale-item-suggestions-0')),
          matching: find.text('Other Seller'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'inventory details show the specific costs of each remaining batch',
    (tester) async {
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 1,
            'currentUserName': 'Manager',
            'isAdmin': true,
            'canBuy': true,
            'staff': [],
          },
          items: [
            {
              'id': 1,
              'displayName': 'HB Pencil',
              'name': 'HB Pencil',
              'sku': 'PEN-1',
              'category': 'Stationery',
              'unitOfMeasure': 'piece',
              'costPrice': 5,
              'sellingPrice': 7,
              'centralQuantity': 10,
              'availableQuantity': 10,
              'totalOnHand': 10,
              'active': true,
              'hasStockHistory': true,
              'version': 0,
              'costBatches': [
                {
                  'batchId': 'receipt-1',
                  'receivedAt': '2026-09-01T08:00:00',
                  'unitCost': 4,
                  'centralQuantity': 5,
                  'sellerQuantity': 0,
                  'quarantineQuantity': 0,
                  'costValue': 20,
                },
                {
                  'batchId': 'receipt-2',
                  'receivedAt': '2026-09-02T08:00:00',
                  'unitCost': 5,
                  'centralQuantity': 5,
                  'sellerQuantity': 0,
                  'quarantineQuantity': 0,
                  'costValue': 25,
                },
              ],
            },
          ],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      await tester.tap(find.byKey(const ValueKey('shop-tab-catalog')));
      await tester.pumpAndSettle();
      tester
          .widget<DataTable>(find.byKey(const ValueKey('shop-inventory-table')))
          .rows
          .single
          .cells
          .first
          .onTap!();
      await tester.pumpAndSettle();
      final table = tester.widget<DataTable>(
        find.byKey(const ValueKey('shop-cost-batches-1')),
      );
      expect(table.rows, hasLength(2));
      expect((table.rows.first.cells[1].child as Text).data, 'GHS 4.00');
      expect((table.rows.last.cells[1].child as Text).data, 'GHS 5.00');
      expect((table.rows.first.cells.last.child as Text).data, 'GHS 20.00');
      expect((table.rows.last.cells.last.child as Text).data, 'GHS 25.00');
    },
  );

  testWidgets(
    'selling price changes through Inventory and is then fixed in Add stock',
    (tester) async {
      Map<String, dynamic>? submittedStock;
      await tester.pumpWidget(
        appWith({
          'currentUserId': 1,
          'currentUserName': 'Manager',
          'isAdmin': true,
          'canBuy': true,
          'staff': [],
        }, onStockAdded: (input) => submittedStock = input),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      await tester.tap(find.byKey(const ValueKey('shop-tab-catalog')));
      await tester.pumpAndSettle();

      tester
          .widget<PopupMenuButton<String>>(
            find.byKey(const ValueKey('shop-inventory-actions-1')),
          )
          .onSelected!('price');
      await tester.pumpAndSettle();
      expect(find.text('Current selling price: GHS 8.00'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('shop-new-selling-price')),
        '9',
      );
      await tester.tap(find.byKey(const ValueKey('shop-confirm-price-change')));
      await tester.pumpAndSettle();
      expect(find.text('Change selling price'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('shop-add-stock')));
      await tester.pumpAndSettle();
      tester
          .widget<DropdownMenu<int>>(
            find.byKey(const ValueKey('purchase-item-search-0')),
          )
          .onSelected!(1);
      await tester.pumpAndSettle();
      final sellingPrice = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('purchase-selling-0')),
          matching: find.byType(TextField),
        ),
      );
      expect(sellingPrice.readOnly, isTrue);
      expect(sellingPrice.controller!.text, '9.00');
      await tester.enterText(
        find.byKey(const ValueKey('purchase-cost-0')),
        '7',
      );
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Add to inventory'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add to inventory'));
      await tester.pumpAndSettle();
      final line = (submittedStock!['lines'] as List).single as Map;
      expect(line['sellingPrice'], 9);
      expect(line['unitCost'], 7);
    },
  );

  testWidgets(
    'Inventory reloads stock from the server on every page and section visit',
    (tester) async {
      var centralStock = 12;
      var quarantinedStock = 0;
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 1,
            'currentUserName': 'Office manager',
            'isAdmin': true,
            'canBuy': true,
            'canManageRoles': true,
            'staff': [],
          },
          readItems: () => [
            {
              'id': 1,
              'name': 'Exercise Book',
              'displayName': 'Exercise Book',
              'sku': 'EXB-80',
              'category': 'Books',
              'unitOfMeasure': 'book',
              'centralQuantity': centralStock,
              'unassignedQuantity': centralStock,
              'availableQuantity': centralStock,
              'heldQuantity': 0,
              'quarantinedQuantity': quarantinedStock,
              'totalOnHand': centralStock + quarantinedStock,
              'active': true,
            },
          ],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');

      final inventoryTab = find.byKey(const ValueKey('shop-tab-catalog'));
      final inventoryTable = find.byKey(const ValueKey('shop-inventory-table'));
      String? centralQuantity() =>
          (tester.widget<DataTable>(inventoryTable).rows.single.cells[2].child
                  as Text)
              .data;

      centralStock = 18;
      await tester.tap(inventoryTab);
      await tester.pumpAndSettle();
      expect(centralQuantity(), '18 book');

      await tester.tap(find.byKey(const ValueKey('shop-tab-overview')));
      await tester.pumpAndSettle();
      centralStock = 15;
      quarantinedStock = 3;
      await tester.tap(inventoryTab);
      await tester.pumpAndSettle();
      expect(centralQuantity(), '15 book');

      quarantinedStock = 5;
      await tester.tap(find.text('Quarantine (1)'));
      await tester.pumpAndSettle();
      expect(find.text('5 book'), findsOneWidget);

      centralStock = 22;
      await tester.tap(find.text('Current stock'));
      await tester.pumpAndSettle();
      expect(centralQuantity(), '22 book');
    },
  );

  testWidgets(
    'Returns shows one pending transaction even for many items and updates live',
    (tester) async {
      final returns = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        appWith({
          'currentUserId': 1,
          'currentUserName': 'Office manager',
          'isAdmin': true,
          'canBuy': true,
          'canManageRoles': true,
          'staff': [],
        }, readCustomerReturns: () => returns),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      expect(find.widgetWithText(ChoiceChip, 'Returns'), findsOneWidget);
      returns.add({
        'id': 7,
        'saleId': 30,
        'buyerName': 'Frank Owusu',
        'receiptReference': 'SHOP-TEST-7',
        'requestType': 'CUSTOMER_RETURN',
        'status': 'PENDING_APPROVAL',
        'requestedAt': '2026-12-21T20:00:00',
        'refundAmount': 80,
        'lines': [
          {
            'id': 1,
            'itemName': 'Exercise Book',
            'quantity': 6,
            'condition': 'GOOD',
          },
          {
            'id': 2,
            'itemName': 'Exercise Book',
            'quantity': 4,
            'condition': 'GOOD',
          },
          {'id': 3, 'itemName': 'Pencil', 'quantity': 1, 'condition': 'GOOD'},
        ],
      });
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Returns (1)'), findsOneWidget);
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-returns')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.text('ITEMS'), findsOneWidget);
      final returnedItems = find.text('10 × Exercise Book + 1 more');
      expect(returnedItems, findsOneWidget);
      final tooltip = find.ancestor(
        of: returnedItems,
        matching: find.byType(Tooltip),
      );
      expect(
        tester.widget<Tooltip>(tooltip).message,
        '10 × Exercise Book\n1 × Pencil',
      );
      returns.first['status'] = 'REFUND_PENDING';
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Returns (1)'), findsOneWidget);
      returns.first['status'] = 'COMPLETED';
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Returns'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Returns (1)'), findsNothing);
    },
  );

  testWidgets(
    'office reconciliation has independent staff and personal account counts',
    (tester) async {
      final periods = <Map<String, dynamic>>[
        {
          'id': 1,
          'staffId': 1,
          'staffName': 'My personal count',
          'status': 'REQUESTED',
          'assignedCounterId': 3,
        },
        {
          'id': 2,
          'staffId': 2,
          'staffName': 'Assigned seller',
          'status': 'REQUESTED',
          'assignedCounterId': 1,
        },
        {
          'id': 3,
          'staffId': 4,
          'staffName': 'Another manager’s seller',
          'status': 'REQUESTED',
          'assignedCounterId': 3,
        },
      ];
      await tester.pumpWidget(
        appWith({
          'currentUserId': 1,
          'currentUserName': 'Ama Manager',
          'isAdmin': true,
          'canManageShop': true,
          'canManageRoles': true,
          'canSellAnyStock': true,
          'canRequestReconciliation': true,
          'canTakePayment': true,
          'staff': [],
        }, periodRecords: periods),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      expect(
        find.widgetWithText(ChoiceChip, 'Reconciliation (2)'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('shop-tab-personalAccounts')),
        findsNothing,
      );
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-accounts')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.text('Staff accounts (1)'), findsOneWidget);
      expect(find.text('My account (1)'), findsOneWidget);
      expect(find.text('Assigned seller'), findsOneWidget);
      expect(find.text('Another manager’s seller'), findsOneWidget);
      expect(find.text('My personal count'), findsNothing);
      final personal = find.text('My account (1)');
      await tester.ensureVisible(personal);
      await tester.pumpAndSettle();
      await tester.tap(personal);
      await tester.pumpAndSettle();
      expect(find.text('My personal count'), findsOneWidget);
      expect(find.text('Assigned seller'), findsNothing);
      expect(find.byKey(const ValueKey('shop-seller-scope-bar')), findsNothing);
      periods.first['status'] = 'CLOSED_BALANCED';
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(ChoiceChip, 'Reconciliation (1)'),
        findsOneWidget,
      );
      expect(find.text('Staff accounts (1)'), findsOneWidget);
      expect(find.text('My account'), findsOneWidget);
    },
  );

  testWidgets(
    'manager menu picks up a reconciliation request while the shop is open',
    (tester) async {
      final periods = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        appWith({
          'currentUserId': 1,
          'currentUserName': 'Ama Manager',
          'isAdmin': true,
          'canBuy': true,
          'canConsign': true,
          'canManageRoles': true,
          'staff': [
            {'id': 2, 'name': 'Other Seller'},
          ],
        }, periodRecords: periods),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      expect(find.widgetWithText(ChoiceChip, 'Reconciliation'), findsOneWidget);
      periods.add({
        'id': 9,
        'staffId': 2,
        'staffName': 'Other Seller',
        'requestedAt': '2026-09-04T15:00:00',
        'requestReason': 'End of term',
        'status': 'REQUESTED',
      });
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(ChoiceChip, 'Reconciliation (1)'),
        findsOneWidget,
      );
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-accounts')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.text('Awaiting manager'), findsOneWidget);
      expect(find.text('Other Seller'), findsWidgets);
    },
  );

  testWidgets(
    'administrator sees control pages and catalogue editor stays simple',
    (tester) async {
      await tester.pumpWidget(
        appWith({
          'currentUserId': 1,
          'currentUserName': 'Ama Admin',
          'isAdmin': true,
          'canBuy': true,
          'canConsign': true,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': false,
          'canManageRoles': true,
          'staff': [],
          'roleOptions': ['BUYER', 'SELLER', 'CASHIER', 'GOODS_STAFF'],
          'units': ['piece', 'book'],
          'categories': ['Books', 'Stationery'],
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('School Shop'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-open-manager-workspace')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('shop-open-seller-workspace')),
        findsOneWidget,
      );
      await openWorkspace(tester, 'manager');

      expect(find.text('Shop Office'), findsOneWidget);
      expect(find.text('Item types'), findsOneWidget);
      expect(find.text('Inventory'), findsOneWidget);
      expect(find.text('Shop staff'), findsOneWidget);
      expect(find.text('Reconciliation'), findsOneWidget);
      expect(find.text('Cash remittances'), findsOneWidget);

      tester
          .widget<ChoiceChip>(
            find.byKey(const ValueKey('shop-tab-remittances')),
          )
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shop-remit-cash')), findsNothing);
      expect(
        find.byKey(const ValueKey('shop-start-reconciliation')),
        findsNothing,
      );

      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-accounts')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shop-start-reconciliation')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shop-remit-cash')), findsNothing);

      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Item types'))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shop-item-types-table')),
        findsOneWidget,
      );
      expect(find.text('Add item type'), findsOneWidget);
      tester
          .widget<PopupMenuButton<String>>(
            find.byKey(const ValueKey('shop-item-type-actions-1')),
          )
          .onSelected!('edit');
      await tester.pumpAndSettle();
      expect(find.text('Edit item type'), findsOneWidget);
      expect(find.byKey(const ValueKey('item-type-category')), findsOneWidget);
      expect(find.text('Parent item (optional)'), findsNothing);
      expect(find.text('Unit cost price (GHS)'), findsNothing);
      expect(find.text('Unit selling price (GHS)'), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      tester
          .widget<PopupMenuButton<String>>(
            find.byKey(const ValueKey('shop-item-type-actions-1')),
          )
          .onSelected!('toggle-active');
      await tester.pumpAndSettle();
      expect(find.text('Item type still has stock'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pumpAndSettle();

      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Inventory'))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.text('Current stock'), findsOneWidget);
      expect(find.text('Stock history'), findsOneWidget);
      expect(find.text('Stock received'), findsNothing);
      expect(find.text('Add item type'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('shop-add-stock')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Add stock'),
        ),
        findsOneWidget,
      );
      expect(find.text('Record stock entering the shop'), findsOneWidget);
      expect(find.textContaining('does not create an expense'), findsOneWidget);
      expect(find.text('Quantity received'), findsOneWidget);
      expect(find.text('Select item'), findsOneWidget);
      expect(
        find.text('Search by name or item code, then select a result'),
        findsOneWidget,
      );
      expect(find.text('Unit cost price (GHS)'), findsOneWidget);
      expect(find.text('Unit selling price (GHS)'), findsOneWidget);
      expect(find.text('LINE TOTAL'), findsOneWidget);
      expect(find.text('GHS 0.00'), findsOneWidget);
      expect(find.text('Additional details'), findsOneWidget);
      expect(find.text('Stock source (optional)'), findsNothing);
      expect(find.text('Source name (optional)'), findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('stock-additional-details')),
      );
      await tester.tap(find.byKey(const ValueKey('stock-additional-details')));
      await tester.pumpAndSettle();
      expect(find.text('Stock source (optional)'), findsNothing);
      expect(find.text('Source name (optional)'), findsNothing);
      expect(find.text('Existing record reference (optional)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('purchase-item-search-1')),
        findsNothing,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('purchase-add-another-item')),
      );
      await tester.tap(find.byKey(const ValueKey('purchase-add-another-item')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('purchase-item-search-1')),
        findsNothing,
      );
      expect(
        find.textContaining('Complete this item before adding another'),
        findsWidgets,
      );

      tester
          .widget<DropdownMenu<int>>(
            find.byKey(const ValueKey('purchase-item-search-0')),
          )
          .onSelected!(1);
      await tester.pumpAndSettle();
      final selectedSearch = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('purchase-item-search-0')),
          matching: find.byType(TextField),
        ),
      );
      expect(
        selectedSearch.controller!.text,
        contains('Exercise Book · 80 pages'),
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('purchase-cost-0')),
            )
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const ValueKey('purchase-selling-0')),
                matching: find.byType(TextField),
              ),
            )
            .readOnly,
        isTrue,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('purchase-selling-0')),
            )
            .controller!
            .text,
        '8.00',
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('purchase-quantity-0'))).width,
        greaterThanOrEqualTo(180),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('purchase-cost-0'))).width,
        greaterThanOrEqualTo(220),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('purchase-selling-0'))).width,
        greaterThanOrEqualTo(220),
      );
      await tester.enterText(
        find.byKey(const ValueKey('purchase-cost-0')),
        '6',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('purchase-add-another-item')),
      );
      await tester.tap(find.byKey(const ValueKey('purchase-add-another-item')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('purchase-item-search-1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('purchase-line-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('purchase-line-1')), findsOneWidget);
    },
  );

  testWidgets(
    'item type accepts a new typed category and leaves pricing to inventory',
    (tester) async {
      Map<String, dynamic>? submitted;
      await tester.pumpWidget(
        appWith({
          'currentUserId': 1,
          'currentUserName': 'Ama Admin',
          'isAdmin': true,
          'canBuy': true,
          'canConsign': false,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': false,
          'canManageRoles': true,
          'staff': <dynamic>[],
          'roleOptions': ['BUYER'],
          'units': ['piece', 'pack'],
          'categories': ['Books', 'Stationery'],
        }, onItemSaved: (input) => submitted = input),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');

      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Item types'))
          .onSelected!(true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-add-item-type')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('item-type-name')),
        'Rice portion',
      );
      final category = tester.widget<DropdownButtonFormField<String>>(
        find.byKey(const ValueKey('item-type-category')),
      );
      expect(find.text('Other / Add new category'), findsNothing);
      category.onChanged!('__OTHER__');
      await tester.pumpAndSettle();
      expect(find.text('New category name'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('item-type-other-category')),
        'Food',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save item type'));
      await tester.pumpAndSettle();

      expect(submitted, isNotNull);
      expect(submitted!['category'], 'Food');
      expect(submitted!.containsKey('parentItemId'), isFalse);
      expect(submitted!.containsKey('costPrice'), isFalse);
      expect(submitted!.containsKey('sellingPrice'), isFalse);
    },
  );

  testWidgets('item type requires a category and an Other category name', (
    tester,
  ) async {
    Map<String, dynamic>? submitted;
    await tester.pumpWidget(
      appWith({
        'currentUserId': 1,
        'currentUserName': 'Ama Admin',
        'isAdmin': true,
        'canBuy': true,
        'canConsign': false,
        'canSell': false,
        'canTakePayment': false,
        'canRelease': false,
        'canHoldStock': false,
        'canManageRoles': true,
        'staff': <dynamic>[],
        'roleOptions': ['BUYER'],
        'units': ['piece'],
        'categories': ['Books', 'Other'],
      }, onItemSaved: (input) => submitted = input),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Item types'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-add-item-type')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('item-type-name')),
      'Lunch bowl',
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Save item type'));
    await tester.pumpAndSettle();
    expect(find.text('Select a category'), findsOneWidget);
    expect(submitted, isNull);

    tester
        .widget<DropdownButtonFormField<String>>(
          find.byKey(const ValueKey('item-type-category')),
        )
        .onChanged!('__OTHER__');
    final categoryDropdown = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: find.byKey(const ValueKey('item-type-category')),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    expect(
      categoryDropdown.items!
          .where(
            (item) =>
                item.child is Text &&
                ((item.child as Text).data ?? '').startsWith('Other'),
          )
          .length,
      1,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save item type'));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
    expect(submitted, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('item-type-other-category')),
      'Catering',
    );
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsNothing);
    expect(submitted, isNull);
  });

  testWidgets('duplicate item code is shown against the code field', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith({
        'currentUserId': 1,
        'currentUserName': 'Ama Admin',
        'isAdmin': true,
        'canBuy': true,
        'canConsign': false,
        'canSell': false,
        'canTakePayment': false,
        'canRelease': false,
        'canHoldStock': false,
        'canManageRoles': true,
        'staff': <dynamic>[],
        'roleOptions': ['BUYER'],
        'units': ['piece'],
        'categories': ['Books'],
      }, itemSaveError: 'This SKU is already used'),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Item types'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-add-item-type')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('item-type-name')),
      'Exercise Book',
    );
    tester
        .widget<DropdownButtonFormField<String>>(
          find.byKey(const ValueKey('item-type-category')),
        )
        .onChanged!('Books');
    await tester.pumpAndSettle();
    tester
        .widget<DropdownButtonFormField<String>>(
          find.byKey(const ValueKey('item-type-code-method')),
        )
        .onChanged!('MANUAL');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('item-type-code')),
      'EXB-80',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save item type'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'This item code is already in use. Enter another code or choose Auto-generate.',
      ),
      findsOneWidget,
    );
    tester
        .widget<DropdownButtonFormField<String>>(
          find.byKey(const ValueKey('item-type-code-method')),
        )
        .onChanged!('AUTO');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This item code is already in use. Enter another code or choose Auto-generate.',
      ),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('item-type-code')), findsNothing);
    expect(
      find.text('A unique item code will be created when you save.'),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('an item type enters inventory after its first stock receipt', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 1,
          'currentUserName': 'Ama Admin',
          'isAdmin': true,
          'canBuy': true,
          'canConsign': false,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': false,
          'canManageRoles': true,
          'staff': [],
          'roleOptions': ['BUYER'],
          'units': ['piece'],
          'categories': ['Stationery'],
        },
        items: [
          for (final entry in [
            (1, 'New type', false),
            (2, 'Depleted type', true),
          ])
            {
              'id': entry.$1,
              'name': entry.$2,
              'displayName': entry.$2,
              'sku': 'ITEM-${entry.$1}',
              'category': 'Stationery',
              'unitOfMeasure': 'piece',
              'costPrice': 2,
              'sellingPrice': entry.$3 ? 3 : 0,
              'centralQuantity': 0,
              'availableQuantity': 0,
              'totalOnHand': 0,
              'unassignedQuantity': 0,
              'heldQuantity': 0,
              'schoolAvailableQuantity': 0,
              'totalReservedQuantity': 0,
              'holders': [],
              'lowStockThreshold': 2,
              'hasStockHistory': entry.$3,
              'lowStock': entry.$3,
              'active': true,
              'version': 0,
            },
        ],
        updateInventoryOnStockReceipt: true,
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');

    Future<void> tab(String label) async {
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
          .onSelected!(true);
      await tester.pumpAndSettle();
    }

    await tab('Item types');
    expect(find.text('New type'), findsOneWidget);
    expect(find.text('Depleted type'), findsOneWidget);
    await tab('Inventory');
    expect(find.text('New type'), findsNothing);
    expect(find.text('Depleted type'), findsOneWidget);
    expect(find.text('Out of stock'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('shop-add-stock')));
    await tester.pumpAndSettle();
    final menu = tester.widget<DropdownMenu<int>>(
      find.byKey(const ValueKey('purchase-item-search-0')),
    );
    expect(menu.dropdownMenuEntries.any((entry) => entry.value == 1), isTrue);
    menu.onSelected!(1);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('purchase-quantity-0')),
      '5',
    );
    await tester.enterText(find.byKey(const ValueKey('purchase-cost-0')), '2');
    await tester.enterText(
      find.byKey(const ValueKey('purchase-selling-0')),
      '3',
    );
    await tester.ensureVisible(
      find.widgetWithText(FilledButton, 'Add to inventory'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add to inventory'));
    await tester.pumpAndSettle();
    expect(find.text('New type'), findsOneWidget);
    expect(find.text('Depleted type'), findsOneWidget);
    expect(find.text('Healthy'), findsOneWidget);
    expect(find.text('Out of stock'), findsOneWidget);
  });

  testWidgets(
    'stock entry searches a large catalogue and saves without a source',
    (tester) async {
      Map<String, dynamic>? submitted;
      final manyItems = List.generate(
        30,
        (index) => {
          'id': index + 1,
          'name': 'Book ${index + 1}',
          'displayName': 'Book ${index + 1}',
          'sku': 'BOOK-${(index + 1).toString().padLeft(2, '0')}',
          'category': 'Books',
          'unitOfMeasure': 'book',
          'costPrice': 5,
          'sellingPrice': 8,
          'centralQuantity': 2,
          'availableQuantity': 2,
          'totalOnHand': 2,
          'unassignedQuantity': 2,
          'heldQuantity': 0,
          'totalReservedQuantity': 0,
          'holders': <dynamic>[],
          'lowStockThreshold': 1,
          'lowStock': false,
          'active': true,
          'version': 0,
        },
      );
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 1,
            'currentUserName': 'Ama Admin',
            'isAdmin': true,
            'canBuy': true,
            'canConsign': false,
            'canSell': false,
            'canTakePayment': false,
            'canRelease': false,
            'canHoldStock': false,
            'canManageRoles': true,
            'staff': <dynamic>[],
            'roleOptions': ['BUYER'],
            'units': ['piece', 'book'],
            'categories': ['Books'],
          },
          items: manyItems,
          onStockAdded: (input) => submitted = input,
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');

      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Inventory'))
          .onSelected!(true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-add-stock')));
      await tester.pumpAndSettle();

      final menu = tester.widget<DropdownMenu<int>>(
        find.byKey(const ValueKey('purchase-item-search-0')),
      );
      expect(menu.filterCallback!(menu.dropdownMenuEntries, ''), hasLength(1));
      expect(
        menu.filterCallback!(menu.dropdownMenuEntries, 'book'),
        hasLength(16),
      );
      menu.onSelected!(1);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('purchase-cost-0')),
        '5',
      );
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Add to inventory'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add to inventory'));
      await tester.pumpAndSettle();

      expect(submitted, isNotNull);
      expect(submitted!.containsKey('sourceType'), isFalse);
      expect(submitted!.containsKey('sourceName'), isFalse);
      expect(submitted!['sourceReference'], '');
      expect((submitted!['lines'] as List), hasLength(1));
    },
  );

  testWidgets(
    'add new item from stock opens the item form and selects the saved item',
    (tester) async {
      Map<String, dynamic>? savedItem;
      Map<String, dynamic>? submittedStock;
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 1,
            'currentUserName': 'Ama Admin',
            'isAdmin': true,
            'canBuy': true,
            'canConsign': false,
            'canSell': false,
            'canTakePayment': false,
            'canRelease': false,
            'canHoldStock': false,
            'canManageRoles': true,
            'staff': <dynamic>[],
            'roleOptions': ['BUYER'],
            'units': ['piece', 'pack'],
            'categories': ['Books', 'Stationery'],
          },
          onItemSaved: (input) => savedItem = input,
          onStockAdded: (input) => submittedStock = input,
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');

      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Inventory'))
          .onSelected!(true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-add-stock')));
      await tester.pumpAndSettle();

      tester
          .widget<DropdownMenu<int>>(
            find.byKey(const ValueKey('purchase-item-search-0')),
          )
          .onSelected!(-1);
      await tester.pumpAndSettle();

      expect(find.text('Add item type'), findsOneWidget);
      expect(find.byKey(const ValueKey('item-type-name')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('item-type-name')),
        'Board eraser',
      );
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('item-type-category')),
          )
          .onChanged!('Stationery');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save item type'));
      await tester.pumpAndSettle();

      expect(savedItem, isNotNull);
      expect(find.byKey(const ValueKey('item-type-name')), findsNothing);
      final itemSearch = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('purchase-item-search-0')),
          matching: find.byType(TextField),
        ),
      );
      expect(itemSearch.controller!.text, contains('Board eraser'));

      await tester.enterText(
        find.byKey(const ValueKey('purchase-cost-0')),
        '4',
      );
      await tester.enterText(
        find.byKey(const ValueKey('purchase-selling-0')),
        '6',
      );
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Add to inventory'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add to inventory'));
      await tester.pumpAndSettle();

      expect(submittedStock, isNotNull);
      final line = Map<String, dynamic>.from(
        (submittedStock!['lines'] as List).single as Map,
      );
      expect(line['itemId'], 99);
      expect(line.containsKey('name'), isFalse);
      expect(line.containsKey('category'), isFalse);
    },
  );

  testWidgets('each shop table opens from its first column', (tester) async {
    await tester.pumpWidget(
      appWith({
        'currentUserId': 1,
        'currentUserName': 'Ama Admin',
        'isAdmin': true,
        'canBuy': true,
        'canConsign': true,
        'canSell': false,
        'canTakePayment': false,
        'canRelease': false,
        'canHoldStock': false,
        'canManageRoles': true,
        'staff': [],
        'roleOptions': ['BUYER', 'SELLER', 'CASHIER', 'GOODS_STAFF'],
        'units': ['piece', 'book'],
        'categories': ['Books', 'Stationery'],
      }),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Item types'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    final itemTypesScroll = tester.widget<SingleChildScrollView>(
      find.byKey(
        const PageStorageKey('shop-item-types-table-horizontal-scroll'),
      ),
    );
    itemTypesScroll.controller!.jumpTo(
      itemTypesScroll.controller!.position.maxScrollExtent,
    );
    expect(itemTypesScroll.controller!.offset, greaterThan(0));

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Inventory'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    final inventoryScroll = tester.widget<SingleChildScrollView>(
      find.byKey(
        const PageStorageKey('shop-inventory-table-horizontal-scroll'),
      ),
    );
    expect(inventoryScroll.controller!.offset, 0);

    inventoryScroll.controller!.jumpTo(
      inventoryScroll.controller!.position.maxScrollExtent,
    );
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Item types'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    final reopenedItemTypes = tester.widget<SingleChildScrollView>(
      find.byKey(
        const PageStorageKey('shop-item-types-table-horizontal-scroll'),
      ),
    );
    expect(reopenedItemTypes.controller!.offset, 0);
  });

  testWidgets(
    'goods officer sees paid pickup and no cashier or stock controls',
    (tester) async {
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 4,
            'currentUserName': 'Goods Officer',
            'isAdmin': false,
            'canBuy': false,
            'canConsign': false,
            'canSell': false,
            'canTakePayment': false,
            'canRelease': true,
            'canHoldStock': false,
            'canManageRoles': false,
            'roles': ['GOODS_STAFF'],
          },
          receipts: [
            {
              'id': 3,
              'reference': 'SHOP-20260901-000003',
              'pickupToken': '482913',
              'status': 'PENDING_COLLECTION',
              'cashierName': 'Cashier',
              'version': 0,
              'sale': {
                'studentName': 'Kofi Mensah',
                'totalAmount': 8,
                'lines': [
                  {'itemName': 'School branded Handkerchief', 'quantity': 10},
                ],
              },
            },
          ],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'seller');

      expect(
        find.widgetWithText(ChoiceChip, 'Release goods (1)'),
        findsOneWidget,
      );
      expect(find.text('Take payment'), findsNothing);
      expect(find.text('Purchases'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('shop-tab-release')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-open-release-goods')));
      await tester.pumpAndSettle();
      expect(find.text('482913'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('shop-release-search')),
        '482913',
      );
      await tester.pump();
      expect(find.textContaining('SHOP-20260901-000003'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('shop-find-order')));
      await tester.pumpAndSettle();
      expect(find.textContaining('SHOP-20260901-000003'), findsOneWidget);
      expect(find.textContaining('Token 482913'), findsNothing);
      expect(
        find.byKey(const ValueKey('shop-reopened-pickup-token')),
        findsNothing,
      );
      expect(find.text('Release'), findsOneWidget);
      final results = find.byKey(const ValueKey('shop-release-search-results'));
      expect(
        find.descendant(
          of: results,
          matching: find.text('10 × School branded Handkerchief'),
        ),
        findsOneWidget,
      );
      expect(find.text('Paid · Awaiting collection'), findsOneWidget);
      expect(find.text('Request cancellation'), findsOneWidget);
      expect(
        find.descendant(of: results, matching: find.byTooltip('Next page')),
        findsNothing,
      );
      expect(
        find.descendant(of: results, matching: find.byType(DataTable)),
        findsNothing,
      );
    },
  );

  testWidgets(
    'release lookup keeps long order details and actions within a narrow dialog',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 4,
            'currentUserName': 'Goods Officer',
            'canRelease': true,
            'roles': ['GOODS_STAFF'],
          },
          receipts: [
            for (var index = 1; index <= 11; index++)
              {
                'id': index,
                'reference':
                    'SHOP-20261222-${index.toString().padLeft(6, '0')}',
                'status': 'PENDING_COLLECTION',
                'sale': {
                  'studentName': 'Frank Owusu',
                  'lines': [
                    {
                      'itemName':
                          'School branded Handkerchief with embroidered school name',
                      'quantity': 10,
                    },
                  ],
                },
              },
          ],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'seller');
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-release')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-open-release-goods')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shop-release-search')),
        'Frank Owusu',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-find-order')));
      await tester.pumpAndSettle();
      final result = find.byKey(const ValueKey('shop-release-result-1'));
      expect(result, findsOneWidget);
      final longItem = find.descendant(
        of: result,
        matching: find.text(
          '10 × School branded Handkerchief with embroidered school name',
        ),
      );
      expect(longItem, findsOneWidget);
      final release = find.byKey(const ValueKey('shop-release-order-1'));
      expect(
        tester.getRect(release).right,
        lessThanOrEqualTo(tester.getRect(result).right),
      );
      expect(
        tester.getRect(longItem).right,
        lessThanOrEqualTo(tester.getRect(result).right),
      );
      expect(
        find.byKey(const ValueKey('shop-release-result-11')),
        findsNothing,
      );
      final nextPage = find.byTooltip('Next page');
      await tester.ensureVisible(nextPage);
      await tester.pumpAndSettle();
      await tester.tap(nextPage);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shop-release-result-11')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('released goods history uses paginated order rows', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 4,
          'currentUserName': 'Stock holder',
          'canRelease': true,
          'canHoldStock': true,
          'canReceiveStock': true,
          'roles': ['STOCK_HOLDER'],
        },
        receipts: [
          for (var i = 1; i <= 13; i++)
            {
              'id': i,
              'reference': 'COLLECTION-$i',
              'status': 'COLLECTED',
              'custodianId': 4,
              'redeemedBy': 4,
              'redeemedAt': '2026-12-${i.toString().padLeft(2, '0')}T10:00:00',
              'cashierName': 'Cashier',
              'sale': {
                'studentName': 'Customer $i',
                'totalAmount': 8,
                'lines': [
                  {'itemName': 'Book', 'quantity': 1},
                ],
              },
            },
          {
            'id': 14,
            'reference': 'STILL-PENDING',
            'status': 'PENDING_COLLECTION',
            'custodianId': 4,
            'sale': {'lines': []},
          },
          {
            'id': 15,
            'reference': 'OTHER-SELLER',
            'status': 'COLLECTED',
            'redeemedBy': 5,
            'custodianId': 5,
            'sale': {'lines': []},
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'seller');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-release')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    final table = find.byKey(const ValueKey('shop-released-goods-table'));
    expect(tester.widget<DataTable>(table).rows.length, 10);
    expect(find.text('1-10 of 13'), findsOneWidget);
    expect(find.text('STILL-PENDING'), findsNothing);
    expect(find.text('OTHER-SELLER'), findsNothing);
    tester
        .widget<IconButton>(
          find.byWidgetPredicate(
            (widget) => widget is IconButton && widget.tooltip == 'Next page',
          ),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(tester.widget<DataTable>(table).rows.length, 3);
    expect(find.text('11-13 of 13'), findsOneWidget);
    final details = find.byKey(
      const ValueKey('shop-released-details-receipt-1'),
    );
    tester.widget<TextButton>(details).onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Released goods details'), findsOneWidget);
    expect(find.text('Collected · Goods released'), findsOneWidget);
  });

  testWidgets('sales history and item performance are separate views', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith({
        'currentUserId': 1,
        'currentUserName': 'Admin',
        'isAdmin': true,
        'canBuy': true,
        'canManageRoles': true,
        'staff': [],
      }),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(find.text('Sales history'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('shop-item-performance-table')),
      findsNothing,
    );
    await tester.tap(find.text('Performance'));
    await tester.pumpAndSettle();
    expect(find.text('Sales history'), findsNothing);
    expect(
      find.byKey(const ValueKey('shop-item-performance-table')),
      findsOneWidget,
    );
    expect(find.widgetWithText(ChoiceChip, 'Last 30 days'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Today'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Today'))
          .selected,
      isTrue,
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Sales history'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Last 30 days'))
          .selected,
      isTrue,
    );
    expect(
      find.byKey(const ValueKey('shop-item-performance-table')),
      findsNothing,
    );
  });

  for (final conflict in [false, true]) {
    testWidgets(
      conflict
          ? 'stale collection release displays the already collected receipt'
          : 'collection release updates the receipt immediately and the code cannot be reused',
      (tester) async {
        var releaseRequests = 0;
        await tester.pumpWidget(
          appWith(
            {
              'currentUserId': 3,
              'currentUserName': 'Admin Seller',
              'isAdmin': true,
              'canBuy': true,
              'canSell': true,
              'canTakePayment': true,
              'canRelease': true,
              'canHoldStock': true,
              'canManageRoles': true,
            },
            receipts: [
              {
                'id': 3,
                'reference': 'SHOP-TEST-COLLECTION',
                'pickupToken': '482913',
                'status': 'PENDING_COLLECTION',
                'cashierId': 3,
                'cashierName': 'Admin Seller',
                'custodianId': 3,
                'version': 0,
                'sale': {
                  'id': 10,
                  'studentName': 'Customer',
                  'totalAmount': 8,
                  'lines': [
                    {'itemName': 'Exercise Book', 'quantity': 1},
                  ],
                },
              },
            ],
            receiptReleaseConflict: conflict,
            onReceiptRelease: (input) {
              expect(input['version'], 0);
              releaseRequests++;
            },
          ),
        );
        await tester.pumpAndSettle();
        await openWorkspace(tester, 'seller');
        expect(
          find.widgetWithText(ChoiceChip, 'Release goods (1)'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('shop-tab-release')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('shop-open-release-goods')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('shop-release-search')),
          '482913',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('shop-find-order')));
        await tester.pumpAndSettle();
        final releaseButton = find.byKey(
          const ValueKey('shop-release-order-3'),
        );
        await tester.ensureVisible(releaseButton);
        await tester.pumpAndSettle();
        await tester.tap(releaseButton);
        await tester.pumpAndSettle();
        final amountSummary = find.byKey(
          const ValueKey('shop-release-amount-summary'),
        );
        expect(amountSummary, findsOneWidget);
        expect(
          find.descendant(of: amountSummary, matching: find.text('GHS 8.00')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AlertDialog).last,
            matching: find.text('1 × Exercise Book'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Confirm release'));
        await tester.pumpAndSettle();
        expect(releaseRequests, 1);
        expect(releaseButton, findsNothing);
        expect(
          find.byKey(const ValueKey('shop-released-goods-table')),
          findsOneWidget,
        );
        expect(find.text('SHOP-TEST-COLLECTION'), findsOneWidget);
        expect(
          find.widgetWithText(ChoiceChip, 'Release goods'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('shop-open-release-goods')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('shop-release-search')),
          '482913',
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('shop-find-order')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('shop-find-order')));
        await tester.pumpAndSettle();
        expect(releaseRequests, 1);
        expect(releaseButton, findsNothing);
        expect(find.text('Collected · Goods released'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'item types can be archived and restored without losing history',
    (tester) async {
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 1,
            'currentUserName': 'Ama Admin',
            'isAdmin': true,
            'canBuy': true,
            'canConsign': true,
            'canSell': false,
            'canTakePayment': false,
            'canRelease': false,
            'canHoldStock': false,
            'canManageRoles': true,
            'staff': [],
            'roleOptions': ['BUYER', 'SELLER', 'CASHIER', 'GOODS_STAFF'],
            'units': ['piece'],
            'categories': ['Stationery'],
          },
          items: [
            {
              'id': 9,
              'name': 'Pencil',
              'displayName': 'Pencil',
              'sku': 'PEN-1',
              'category': 'Stationery',
              'unitOfMeasure': 'piece',
              'costPrice': 1,
              'sellingPrice': 2,
              'margin': 1,
              'centralQuantity': 0,
              'availableQuantity': 0,
              'totalOnHand': 0,
              'unassignedQuantity': 0,
              'heldQuantity': 0,
              'totalReservedQuantity': 0,
              'holders': [],
              'lowStockThreshold': 2,
              'lowStock': true,
              'active': true,
              'version': 0,
            },
          ],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');

      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Item types'))
          .onSelected!(true);
      await tester.pumpAndSettle();
      tester
          .widget<PopupMenuButton<String>>(
            find.byKey(const ValueKey('shop-item-type-actions-9')),
          )
          .onSelected!('toggle-active');
      await tester.pumpAndSettle();
      expect(find.text('Archive item type?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Archived'), findsOneWidget);

      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Inventory'))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.textContaining('No active item types'), findsOneWidget);
      expect(find.text('Pencil'), findsNothing);

      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Item types'))
          .onSelected!(true);
      await tester.pumpAndSettle();
      tester
          .widget<PopupMenuButton<String>>(
            find.byKey(const ValueKey('shop-item-type-actions-9')),
          )
          .onSelected!('toggle-active');
      await tester.pumpAndSettle();
      expect(find.text('Restore item type?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
      expect(find.text('Active'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-item-type-actions-9')),
        findsOneWidget,
      );
    },
  );

  testWidgets('inventory adjustment waits for approval before changing stock', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith({
        'currentUserId': 1,
        'currentUserName': 'Ama Admin',
        'isAdmin': true,
        'canBuy': true,
        'canAdjustInventory': true,
        'canConsign': true,
        'canSell': false,
        'canTakePayment': false,
        'canRelease': false,
        'canHoldStock': false,
        'canManageRoles': true,
        'staff': [],
        'inventoryApprovers': [
          {'id': 2, 'name': 'Kofi Reviewer'},
        ],
        'roleOptions': ['BUYER', 'SELLER', 'CASHIER', 'GOODS_STAFF'],
        'units': ['piece', 'book'],
        'categories': ['Books'],
      }),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Inventory'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(find.text('Adjustments'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('shop-inventory-adjustments-table')),
      findsNothing,
    );

    final inventory = tester.widget<DataTable>(
      find.byKey(const ValueKey('shop-inventory-table')),
    );
    inventory.rows.first.cells.first.onTap!();
    await tester.pumpAndSettle();
    expect(find.text('Item information'), findsOneWidget);
    expect(find.text('Held for inspection'), findsOneWidget);
    expect(
      find.textContaining(
        'Held for inspection means returned, damaged or questionable stock',
      ),
      findsOneWidget,
    );
    tester
        .widget<TextButton>(
          find.byKey(const ValueKey('shop-request-adjustment-1')),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Request inventory adjustment'), findsOneWidget);
    expect(
      find.textContaining('Current unassigned quantity: 12 book'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('inventory-adjustment-quantity')),
      '3',
    );
    await tester.enterText(
      find.byKey(const ValueKey('inventory-adjustment-reason')),
      'Three books were damaged by water',
    );
    await tester.pumpAndSettle();
    expect(find.text('Proposed change: 12 → 9 book'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inventory-adjustment-submit')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Adjustments'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('shop-inventory-adjustments-table')),
      findsOneWidget,
    );
    expect(find.text('12 → 9 book'), findsOneWidget);
    expect(find.text('Pending Approval'), findsOneWidget);
    await tester.tap(find.text('Current stock'));
    await tester.pumpAndSettle();
    expect(find.text('12 book'), findsWidgets);
    tester
        .widget<DataTable>(find.byKey(const ValueKey('shop-inventory-table')))
        .rows
        .first
        .cells
        .first
        .onTap!();
    await tester.pumpAndSettle();
    final pendingButton = tester.widget<TextButton>(
      find.byKey(const ValueKey('shop-request-adjustment-1')),
    );
    expect(pendingButton.onPressed, isNull);
  });

  testWidgets('stock received is a sortable modern table', (tester) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 1,
          'currentUserName': 'Ama Admin',
          'isAdmin': true,
          'canBuy': true,
          'canConsign': true,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': false,
          'canManageRoles': true,
          'staff': [],
          'roleOptions': ['BUYER', 'SELLER', 'CASHIER', 'GOODS_STAFF'],
          'units': ['piece'],
          'categories': ['Books'],
        },
        purchases: [
          {
            'id': 1,
            'supplier': 'Zeta Market',
            'purchaseDate': [2026, 8, 30],
            'buyerName': 'Zoe Buyer',
            'totalCost': 12,
            'notes': '',
            'lines': [
              {
                'itemName': 'Marker',
                'quantity': 2,
                'unitCost': 6,
                'lineTotal': 12,
              },
              {
                'itemName': 'Pencil',
                'quantity': 3,
                'unitCost': 2,
                'lineTotal': 6,
              },
            ],
          },
          {
            'id': 2,
            'supplier': 'Alpha Supplies',
            'purchaseDate': [2026, 9, 1],
            'buyerName': 'Ama Buyer',
            'totalCost': 5,
            'notes': 'Checked',
            'lines': [
              {'itemName': 'Pen', 'quantity': 5, 'unitCost': 1, 'lineTotal': 5},
            ],
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Inventory'))
        .onSelected!(true);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Stock history'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('shop-stock-history-table')),
      findsOneWidget,
    );
    expect(find.text('01 Sep 2026'), findsOneWidget);
    expect(find.text('[2026, 9, 1]'), findsNothing);
    expect(find.text('Stock received'), findsNWidgets(2));

    var table = tester.widget<DataTable>(
      find.byKey(const ValueKey('shop-stock-history-table')),
    );
    expect(table.rows, hasLength(2));
    for (var column = 0; column < 5; column++) {
      table.columns[column].onSort!(column, true);
      await tester.pumpAndSettle();
      table = tester.widget<DataTable>(
        find.byKey(const ValueKey('shop-stock-history-table')),
      );
    }

    table.columns[0].onSort!(0, true);
    await tester.pumpAndSettle();
    table = tester.widget<DataTable>(
      find.byKey(const ValueKey('shop-stock-history-table')),
    );
    table.rows.first.cells.first.onTap!();
    await tester.pumpAndSettle();
    expect(find.text('Stock receipt details'), findsOneWidget);
    expect(
      find.textContaining('Purchased elsewhere · Zeta Market · 30/08/2026'),
      findsOneWidget,
    );
    expect(find.text('UNIT COST'), findsWidgets);
    expect(find.text('LINE TOTAL'), findsWidgets);
  });

  testWidgets(
    'quarantine transfers require physical confirmation and restore discounted goods as a separate item',
    (tester) async {
      final transfers = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        appWith({
          'currentUserId': 1,
          'currentUserName': 'Shop manager',
          'isAdmin': true,
          'canBuy': true,
          'canManageRoles': true,
          'staff': [],
        }, onQuarantineTransfer: transfers.add),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-catalog')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quarantine'));
      await tester.pumpAndSettle();
      expect(find.text('No stock is held for inspection.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('shop-move-to-quarantine')));
      await tester.pumpAndSettle();
      final quantity = find.byKey(
        const ValueKey('quarantine-transfer-quantity'),
      );
      final reason = find.byKey(const ValueKey('quarantine-transfer-reason'));
      final confirm = find.byKey(
        const ValueKey('quarantine-transfer-confirmed'),
      );
      final submit = find.byKey(const ValueKey('quarantine-transfer-submit'));
      await tester.enterText(quantity, '13');
      await tester.pumpAndSettle();
      expect(find.text('Only 12 units are available'), findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(quantity, '4');
      await tester.enterText(reason, 'Damaged covers');
      await tester.pumpAndSettle();
      expect(find.text('Only 12 units are available'), findsNothing);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      tester.widget<CheckboxListTile>(confirm).onChanged!(true);
      await tester.pumpAndSettle();
      tester.widget<FilledButton>(submit).onPressed!();
      await tester.pumpAndSettle();
      expect(transfers.single['action'], 'QUARANTINE');
      expect(transfers.single['quantity'], 4);
      expect(find.text('4 book'), findsOneWidget);
      expect(find.text('Quarantine (1)'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('shop-restore-quarantine-1')),
      );
      await tester.pumpAndSettle();
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('shop-restore-quarantine-1')),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      final price = find.byKey(const ValueKey('quarantine-transfer-price'));
      expect(tester.widget<TextFormField>(price).controller!.text, '8.00');
      await tester.enterText(quantity, '2');
      await tester.enterText(price, '5.00');
      await tester.enterText(reason, 'Fit for resale at a discount');
      await tester.pumpAndSettle();
      expect(find.textContaining('separate resale item type'), findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      tester.widget<CheckboxListTile>(confirm).onChanged!(true);
      await tester.pumpAndSettle();
      tester.widget<FilledButton>(submit).onPressed!();
      await tester.pumpAndSettle();
      expect(transfers.last['action'], 'RESTORE');
      expect(transfers.last['quantity'], 2);
      expect(transfers.last['sellingPrice'], 5);
      expect(find.text('2 book'), findsOneWidget);
      await tester.tap(find.text('Current stock'));
      await tester.pumpAndSettle();
      expect(find.text('Exercise Book · 80 pages'), findsOneWidget);
      expect(
        find.text('Exercise Book · 80 pages · Resale GHS 5.00'),
        findsOneWidget,
      );
      await tester.tap(find.text('Quarantine (1)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('shop-restore-quarantine-1')),
      );
      await tester.pumpAndSettle();
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('shop-restore-quarantine-1')),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(price).controller!.text, '8.00');
      await tester.enterText(quantity, '2');
      await tester.enterText(
        reason,
        'Inspected and fit for resale at original price',
      );
      tester.widget<CheckboxListTile>(confirm).onChanged!(true);
      await tester.pumpAndSettle();
      tester.widget<FilledButton>(submit).onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('No stock is held for inspection.'), findsOneWidget);
      expect(transfers.last['sellingPrice'], 8);
    },
  );

  testWidgets('shop registers are sortable and paginated consistently', (
    tester,
  ) async {
    final items = List.generate(
      11,
      (index) => {
        'id': index + 1,
        'name': 'Item ${index + 1}',
        'displayName': 'Item ${index + 1}',
        'sku': 'ITEM-${(index + 1).toString().padLeft(2, '0')}',
        'category': index.isEven ? 'Books' : 'Uniforms',
        'unitOfMeasure': 'piece',
        'costPrice': index + 1,
        'sellingPrice': index + 3,
        'margin': 2,
        'centralQuantity': 20 - index,
        'availableQuantity': 20 - index - (index == 1 ? 2 : 0),
        'totalOnHand':
            20 -
            index +
            (index == 0
                ? 9
                : index == 1
                ? 1
                : 0),
        'unassignedQuantity': 20 - index,
        'heldQuantity': index == 0 ? 7 : 0,
        'totalReservedQuantity': index == 0
            ? 1
            : index == 1
            ? 2
            : 0,
        'quarantinedQuantity': index == 0
            ? 2
            : index == 1
            ? 1
            : 0,
        if (index == 0) 'schoolAvailableQuantity': 26,
        'holders': index == 0
            ? [
                {
                  'consignmentId': 1,
                  'holderName': 'Store Officer',
                  'locationName': 'Main store',
                  'status': 'ACTIVE',
                  'quantity': 7,
                  'reservedQuantity': 1,
                  'availableQuantity': 6,
                },
              ]
            : [],
        'lowStockThreshold': 3,
        'lowStock': false,
        'active': true,
        'createdAt': DateTime.now()
            .subtract(Duration(hours: index == 0 ? 1 : 48 + index))
            .toIso8601String(),
        'version': 0,
      },
    );
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 1,
          'currentUserName': 'Ama Admin',
          'isAdmin': true,
          'canBuy': true,
          'canConsign': true,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': false,
          'canManageRoles': true,
          'staff': [],
          'roleOptions': ['BUYER'],
          'units': ['piece'],
          'categories': ['Books', 'Uniforms'],
        },
        items: items,
        consignments: [
          {
            'id': 1,
            'sellerName': 'Store Officer',
            'itemName': 'Item 1',
            'status': 'ACTIVE',
            'assignedQuantity': 10,
            'soldQuantity': 2,
            'reservedQuantity': 1,
            'availableQuantity': 7,
            'holderId': 4,
          },
        ],
        sales: [
          {
            'id': 1,
            'createdAt': [2026, 9, 1, 14, 5, 0],
            'studentName': 'Kojo Mensah',
            'modelType': 'IMMEDIATE_RELEASE',
            'processedByName': 'Ama Admin',
            'paymentMethod': 'CASH',
            'status': 'COMPLETED',
            'totalAmount': 8,
            'profit': 2,
            'lines': [
              {
                'itemId': 1,
                'itemName': 'Item 1',
                'quantity': 1,
                'lineTotal': 8,
              },
            ],
          },
        ],
        auditEvents: [
          {
            'id': 1,
            'action': 'RETURNED',
            'entityType': 'CONSIGNMENT',
            'actorName': 'Ama Admin',
            'details': '2 pieces returned from Kofi Nketia · Unsold',
            'occurredAt': [2026, 9, 1, 16, 45, 0],
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Inventory'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    final inventoryFinder = find.byKey(const ValueKey('shop-inventory-table'));
    expect(inventoryFinder, findsOneWidget);
    var inventory = tester.widget<DataTable>(inventoryFinder);
    expect(
      inventory.columns.take(7).every((column) => column.onSort != null),
      isTrue,
    );
    expect(inventory.columns, hasLength(9));
    expect(find.text('DATE ADDED'), findsOneWidget);
    expect(find.text('HELD FOR INSPECTION'), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-new-item-1')), findsOneWidget);
    expect(find.text('CENTRAL STOCK'), findsOneWidget);
    expect(find.text('STOCK WITH SELLERS'), findsOneWidget);
    expect(find.text('AVAILABLE TO SELL'), findsOneWidget);
    expect(find.text('TOTAL STOCK'), findsOneWidget);
    final first = inventory.rows.firstWhere(
      (row) => (row.key as ValueKey).value == 'shop-item-1',
    );
    expect((first.cells[2].child as Text).data, '20 piece');
    expect((first.cells[3].child as Text).data, '7 piece');
    expect((first.cells[4].child as Text).data, '26 piece');
    expect((first.cells[5].child as Text).data, '29 piece');
    expect((first.cells[6].child as Text).data, '2 piece');
    await tester.tap(find.text('Quarantine (2)'));
    await tester.pumpAndSettle();
    expect(inventoryFinder, findsNothing);
    final quarantineTable = tester.widget<DataTable>(
      find.byKey(const ValueKey('shop-quarantine-table')),
    );
    expect(quarantineTable.columns.length, 3);
    expect(find.text('QUARANTINED QUANTITY'), findsOneWidget);
    expect(find.text('AVAILABLE TO SELL'), findsNothing);
    expect(find.text('TOTAL STOCK'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Details'), findsNothing);
    expect(find.text('Return to inventory'), findsNWidgets(2));
    final inspectionRows = quarantineTable.rows;
    expect(inspectionRows.length, 2);
    expect(
      inspectionRows.map((row) => (row.key as ValueKey).value),
      containsAll(['shop-quarantined-item-1', 'shop-quarantined-item-2']),
    );
    expect((inspectionRows.first.cells[1].child as Text).data, '2 piece');
    await tester.tap(find.text('Current stock'));
    await tester.pumpAndSettle();
    final older = inventory.rows.firstWhere(
      (row) => (row.key as ValueKey).value == 'shop-item-2',
    );
    expect((older.cells[2].child as Text).data, '19 piece');
    expect((older.cells[3].child as Text).data, '0 piece');
    expect((older.cells[4].child as Text).data, '17 piece');
    expect((older.cells[5].child as Text).data, '20 piece');
    expect(find.text('29 piece'), findsOneWidget);
    inventory.rows.first.cells.first.onTap!();
    await tester.pumpAndSettle();
    expect(find.text('Item information'), findsOneWidget);
    expect(find.text('Available to sell'), findsOneWidget);
    tester
        .widget<OutlinedButton>(
          find.byKey(const ValueKey('shop-item-holders-1')),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Who holds Item 1?'), findsOneWidget);
    expect(find.text('Store Officer'), findsOneWidget);
    expect(find.text('Main store'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('1-10 of 11'), findsOneWidget);

    final rowsMenu = tester.widget<DropdownButton<int>>(
      find.byType(DropdownButton<int>).first,
    );
    rowsMenu.onChanged!(5);
    await tester.pumpAndSettle();
    expect(find.text('1-5 of 11'), findsOneWidget);
    tester
        .widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.chevron_right).last,
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('6-10 of 11'), findsOneWidget);

    inventory = tester.widget<DataTable>(inventoryFinder);
    inventory.columns[1].onSort!(1, false);
    await tester.pumpAndSettle();
    expect(tester.widget<DataTable>(inventoryFinder).sortColumnIndex, 1);
    inventory = tester.widget<DataTable>(inventoryFinder);
    inventory.columns[3].onSort!(3, false);
    await tester.pumpAndSettle();
    expect(tester.widget<DataTable>(inventoryFinder).sortColumnIndex, 3);
    expect(
      (tester.widget<DataTable>(inventoryFinder).rows.first.key as ValueKey)
          .value,
      'shop-item-1',
    );

    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-consignments')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    final custody = tester.widget<DataTable>(
      find.byKey(const ValueKey('shop-stock-custody-table')),
    );
    expect(
      custody.columns.take(7).every((column) => column.onSort != null),
      isTrue,
    );

    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-sales-table')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('shop-item-performance-table')),
      findsNothing,
    );
    expect(find.text('01 Sep 2026'), findsOneWidget);
    expect(find.text('2:05 PM'), findsOneWidget);
    expect(find.textContaining('[2026, 9, 1'), findsNothing);
    await tester.ensureVisible(find.text('Performance'));
    await tester.tap(find.text('Performance'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('shop-item-performance-table')),
      findsOneWidget,
    );
    tester.widget<ListView>(find.byType(ListView).first).controller!.jumpTo(0);
    await tester.pumpAndSettle();

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Audit trail'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(find.text('Date range'), findsOneWidget);
    expect(find.text('01 Sep 2026'), findsOneWidget);
    expect(find.text('4:45 PM'), findsOneWidget);
    expect(
      find.textContaining('2 pieces returned from Kofi Nketia · Unsold'),
      findsOneWidget,
    );
  });

  testWidgets('owner shop report is period based, sortable and configurable', (
    tester,
  ) async {
    Uri? downloadedReport;
    await tester.pumpWidget(
      appWith({
        'currentUserId': 1,
        'currentUserName': 'Ama Admin',
        'isAdmin': true,
        'canBuy': true,
        'canConsign': true,
        'canSell': false,
        'canTakePayment': false,
        'canRelease': false,
        'canHoldStock': false,
        'canManageRoles': true,
        'staff': [],
        'roleOptions': ['BUYER'],
        'units': ['book'],
        'categories': ['Books'],
      }, onReportDownload: (uri) => downloadedReport = uri),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Reports'))
        .onSelected!(true);
    await tester.pumpAndSettle();

    expect(find.text('Shop accounting report'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'This term'), findsOneWidget);
    expect(find.textContaining('Custom dates: From'), findsOneWidget);
    expect(find.text('GHS 32.00'), findsWidgets);
    expect(
      find.byKey(const ValueKey('shop-accounting-sales-table')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('shop-report-section-INVENTORY')),
      findsNothing,
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('shop-export-accounting-csv')),
          )
          .onPressed,
      isNotNull,
    );
    const views = {
      'SALES_PAYMENTS': 'shop-accounting-sales-table',
      'ADJUSTMENTS': 'shop-accounting-adjustments-table',
      'RECONCILIATIONS': 'shop-accounting-reconciliations-table',
      'REMITTANCES': 'shop-accounting-remittances-table',
      'CASH_HELD': 'shop-accounting-cash-held-table',
      'DAILY_SALES': 'shop-report-sales-table',
      'ITEM_PERFORMANCE': 'shop-report-performance-table',
      'INVENTORY': 'shop-report-inventory-table',
      'STAFF_STOCK': 'shop-report-staff-stock-table',
      'RETURNS': 'shop-report-returns-table',
    };
    for (final view in views.entries) {
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('shop-report-view')),
          )
          .onChanged!(view.key);
      await tester.pumpAndSettle();
      for (final tableKey in views.values) {
        expect(
          find.byKey(ValueKey(tableKey)),
          tableKey == view.value ? findsOneWidget : findsNothing,
        );
      }
      final table = tester.widget<DataTable>(find.byKey(ValueKey(view.value)));
      expect(table.columns.every((column) => column.onSort != null), isTrue);
    }

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Last 7 days'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Last 7 days'))
          .selected,
      isTrue,
    );

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'This term'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'This term'))
          .selected,
      isTrue,
    );
    expect(
      find.textContaining('Custom dates: From 25 Aug 2026 to'),
      findsOneWidget,
    );

    tester
        .widget<FilledButton>(
          find.byKey(const ValueKey('shop-download-report')),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Generate PDF report'), findsWidgets);
    expect(downloadedReport, isNull);
    expect(find.text('1 section selected'), findsOneWidget);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('shop-report-section-RETURNS')),
          )
          .value,
      isTrue,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Clear all'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('shop-generate-pdf-report')),
          )
          .onPressed,
      isNull,
    );
    for (final section in ['RECONCILIATIONS', 'ITEM_PERFORMANCE']) {
      tester
          .widget<CheckboxListTile>(
            find.byKey(ValueKey('shop-report-section-$section')),
          )
          .onChanged!(true);
      await tester.pumpAndSettle();
    }
    tester
        .widget<FilledButton>(
          find.byKey(const ValueKey('shop-generate-pdf-report')),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(downloadedReport, isNotNull);
    expect(downloadedReport!.queryParameters['sections']!.split(',').toSet(), {
      'RECONCILIATIONS',
      'ITEM_PERFORMANCE',
    });
  });

  testWidgets('bursar can open reports and manage sellers', (tester) async {
    await tester.pumpWidget(
      appWith({
        'currentUserId': 5,
        'currentUserName': 'School Bursar',
        'isAdmin': false,
        'canViewReports': true,
        'canBuy': false,
        'canConsign': false,
        'canSell': false,
        'canTakePayment': false,
        'canRelease': false,
        'canHoldStock': false,
        'canManageRoles': true,
        'staff': [],
        'roleOptions': [],
        'units': ['book'],
        'categories': ['Books'],
      }),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');

    expect(find.widgetWithText(ChoiceChip, 'Reports'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Item types'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Shop staff'), findsOneWidget);
  });

  testWidgets(
    'seller-only staff enter Seller directly before and after a sale',
    (tester) async {
      final context = <String, dynamic>{
        'currentUserId': 7,
        'currentUserName': 'Ama Seller',
        'isAdmin': false,
        'canManageShop': false,
        'canSell': true,
        'canTakePayment': true,
        'canSellAnyStock': false,
        'canHoldStock': true,
        'canReceiveStock': true,
        'canRelease': true,
        'hasPaymentHistory': false,
        'roles': ['SELLER'],
      };
      final sales = [
        {
          'id': 11,
          'processedBy': 7,
          'processedByName': 'Ama Seller',
          'buyerName': 'Own customer',
          'paymentMethod': 'CASH',
          'totalAmount': 8,
          'createdAt': '2026-12-22T09:00:00',
          'status': 'COLLECTED',
          'lines': [],
        },
        {
          'id': 12,
          'processedBy': 8,
          'processedByName': 'Other Seller',
          'buyerName': 'Other customer',
          'paymentMethod': 'CASH',
          'totalAmount': 8,
          'createdAt': '2026-12-22T09:00:00',
          'status': 'COLLECTED',
          'lines': [],
        },
      ];
      void expectSellerOnly() {
        expect(find.text('Seller'), findsOneWidget);
        expect(find.text('Shop Office'), findsNothing);
        expect(
          find.byKey(const ValueKey('shop-open-manager-workspace')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('shop-open-seller-workspace')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('shop-switch-workspace')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('shop-tab-staff')), findsNothing);
        expect(find.byKey(const ValueKey('shop-tab-catalog')), findsNothing);
        expect(find.byKey(const ValueKey('shop-tab-sales')), findsOneWidget);
      }

      await tester.pumpWidget(appWith(context, sales: sales));
      await tester.pumpAndSettle();
      expectSellerOnly();

      context['hasPaymentHistory'] = true;
      context['canViewPersonalActivity'] = true;
      await tester.tap(find.byTooltip('Refresh shop'));
      await tester.pumpAndSettle();
      expectSellerOnly();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(appWith(context, sales: sales));
      await tester.pumpAndSettle();
      expectSellerOnly();
      await tester.tap(find.byKey(const ValueKey('shop-tab-sales')));
      await tester.pumpAndSettle();
      expect(find.text('Own customer'), findsOneWidget);
      expect(find.text('Other customer'), findsNothing);
    },
  );

  testWidgets(
    'former cashier with history retains personal settlement without Office access',
    (tester) async {
      await tester.pumpWidget(
        appWith({
          'currentUserId': 7,
          'currentUserName': 'Former cashier',
          'isAdmin': false,
          'canManageShop': false,
          'canSell': false,
          'canSellAnyStock': false,
          'canTakePayment': false,
          'canViewPersonalActivity': true,
          'hasPaymentHistory': true,
          'canRequestReconciliation': true,
          'roles': [],
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('Seller'), findsOneWidget);
      expect(find.text('Shop Office'), findsNothing);
      expect(find.byKey(const ValueKey('shop-switch-workspace')), findsNothing);
      expect(find.byKey(const ValueKey('shop-tab-sales')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-tab-remittances')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shop-tab-accounts')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('shop-tab-sales')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shop-receive-payment')), findsNothing);
      expect(find.byKey(const ValueKey('shop-sell-immediate')), findsNothing);
    },
  );

  testWidgets(
    'staff with both permissions see both workspaces and return to Seller after cashier access is withdrawn',
    (tester) async {
      final context = <String, dynamic>{
        'currentUserId': 7,
        'currentUserName': 'Ama Seller Cashier',
        'isAdmin': false,
        'canManageShop': false,
        'canSell': true,
        'canTakePayment': true,
        'canSellAnyStock': true,
        'canHoldStock': true,
        'canReceiveStock': true,
        'hasPaymentHistory': true,
        'canViewPersonalActivity': true,
        'roles': ['SELLER', 'CASHIER'],
      };
      await tester.pumpWidget(appWith(context));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shop-open-manager-workspace')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('shop-open-seller-workspace')),
        findsOneWidget,
      );
      await openWorkspace(tester, 'manager');
      expect(
        find.byKey(const ValueKey('shop-switch-workspace')),
        findsOneWidget,
      );
      expect(find.text('Shop Office'), findsOneWidget);
      context['canSellAnyStock'] = false;
      context['roles'] = ['SELLER'];
      await tester.tap(find.byTooltip('Refresh shop'));
      await tester.pumpAndSettle();
      expect(find.text('Seller'), findsOneWidget);
      expect(find.text('Shop Office'), findsNothing);
      expect(find.byKey(const ValueKey('shop-switch-workspace')), findsNothing);
    },
  );

  testWidgets('seller can give only stock they personally hold', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 7,
          'currentUserName': 'Ama Seller',
          'isAdmin': false,
          'canBuy': false,
          'canConsign': false,
          'canSell': true,
          'canTakePayment': false,
          'canRelease': true,
          'canHoldStock': true,
          'canManageRoles': false,
          'roles': ['SELLER'],
        },
        consignments: [
          {
            'id': 11,
            'holderId': 7,
            'holderName': 'Ama Seller',
            'itemId': 1,
            'itemName': 'My Exercise Book',
            'status': 'ACTIVE',
            'availableQuantity': 5,
            'sellingPrice': 8,
          },
          {
            'id': 12,
            'holderId': 9,
            'holderName': 'Other Staff',
            'itemId': 2,
            'itemName': 'Other Staff Marker',
            'status': 'ACTIVE',
            'availableQuantity': 4,
            'sellingPrice': 6,
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('shop-open-manager-workspace')),
      findsNothing,
    );
    await openWorkspace(tester, 'seller');

    await tester.tap(find.byKey(const ValueKey('shop-tab-sales')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sell and hand over now'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shop-sale-item-search-0')),
      'My Exercise',
    );
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('shop-sale-item-suggestions-0')),
        matching: find.text('My Exercise Book'),
      ),
      findsOneWidget,
    );
    expect(find.text('5 available'), findsOneWidget);
    expect(find.text('GHS 8.00 each'), findsOneWidget);
    expect(find.textContaining('Other Staff Marker'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('shop-sell-collection')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-sell-collection')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shop-sale-item-search-0')),
      'My Exercise',
    );
    await tester.pumpAndSettle();
    expect(find.text('Ama Seller'), findsOneWidget);
    expect(find.text('Other Staff'), findsNothing);
  });

  testWidgets('sale item facts and quantity fit a narrow sales form', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 7,
          'currentUserName': 'Ama Seller',
          'canSell': true,
          'canRelease': true,
          'canHoldStock': true,
          'roles': ['SELLER'],
        },
        consignments: [
          {
            'id': 11,
            'holderId': 7,
            'holderName': 'Ama Seller',
            'itemId': 1,
            'itemName':
                'School branded Handkerchief with embroidered school name',
            'status': 'ACTIVE',
            'availableQuantity': 30,
            'sellingPrice': 68,
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'seller');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    final sell = find.byKey(const ValueKey('shop-sell-immediate'));
    await tester.ensureVisible(sell);
    await tester.pumpAndSettle();
    await tester.tap(sell);
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('shop-sale-item-search-0'));
    await tester.enterText(search, 'Handkerchief');
    await tester.pumpAndSettle();
    final option = find.byKey(const ValueKey('shop-sale-item-option-11'));
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: option, matching: find.text('30 available')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: option, matching: find.text('GHS 68.00 each')),
      findsOneWidget,
    );
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(find.text('Add another item'), findsOneWidget);
    expect(
      find.text('School branded Handkerchief with embroidered school name'),
      findsOneWidget,
    );
    expect(find.text('Ama Seller · GHS 68.00 each'), findsOneWidget);
    final quantity = find.byKey(const ValueKey('shop-sale-quantity-11'));
    await tester.enterText(quantity, '31');
    await tester.pump();
    expect(find.text('Only 30 available from this seller.'), findsOneWidget);
    await tester.enterText(quantity, '2');
    await tester.pump();
    expect(find.text('Only 30 available from this seller.'), findsNothing);
    expect(find.text('GHS 136.00'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'sale item search filters an entire long catalogue by name and code',
    (tester) async {
      final catalogue = [
        for (var i = 1; i <= 40; i++)
          {
            'id': i,
            'name': 'Exercise Book ${i.toString().padLeft(2, '0')}',
            'displayName': 'Exercise Book ${i.toString().padLeft(2, '0')}',
            'sku': 'EXB-${i.toString().padLeft(2, '0')}',
            'category': 'Books',
            'unitOfMeasure': 'book',
            'sellingPrice': 8,
            'availableQuantity': 0,
            'centralQuantity': 0,
            'active': true,
          },
      ];
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 7,
            'currentUserName': 'Ama Seller',
            'canSell': true,
            'canHoldStock': true,
            'roles': ['SELLER'],
          },
          items: catalogue,
          consignments: [
            for (final item in catalogue)
              {
                'id': item['id'],
                'holderId': 7,
                'holderName': 'Ama Seller',
                'itemId': item['id'],
                'itemName': item['displayName'],
                'status': 'ACTIVE',
                'availableQuantity': 30,
                'sellingPrice': 8,
              },
          ],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'seller');
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-sell-immediate')));
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('shop-sale-item-search-0'));
      final suggestions = find.byKey(
        const ValueKey('shop-sale-item-suggestions-0'),
      );
      expect(suggestions, findsNothing);
      await tester.enterText(search, 'book');
      await tester.pumpAndSettle();
      expect(find.text('40 matching items'), findsOneWidget);
      expect(tester.getSize(suggestions).height, lessThanOrEqualTo(286));
      final scrollable = find.descendant(
        of: suggestions,
        matching: find.byType(Scrollable),
      );
      await tester.ensureVisible(find.text('40 matching items'));
      await tester.pumpAndSettle();
      final lastItem = find.byKey(const ValueKey('shop-sale-item-option-40'));
      await tester.scrollUntilVisible(
        lastItem,
        220,
        scrollable: scrollable,
        maxScrolls: 50,
      );
      expect(lastItem, findsOneWidget);
      await tester.enterText(search, 'EXB-40');
      await tester.pumpAndSettle();
      expect(lastItem, findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-sale-item-option-1')),
        findsNothing,
      );
      await tester.enterText(search, 'not in stock');
      await tester.pumpAndSettle();
      expect(suggestions, findsNothing);
      expect(
        find.text('No available items match your search.'),
        findsOneWidget,
      );
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      expect(suggestions, findsNothing);
      expect(find.text('No available items match your search.'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('stock issue shows a persistent maximum quantity warning', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 1,
          'currentUserName': 'Ama Admin',
          'isAdmin': true,
          'canBuy': true,
          'canConsign': true,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': false,
          'canManageRoles': true,
          'staff': [
            {'id': 9, 'name': 'Kofi Storekeeper'},
          ],
          'roleOptions': ['SELLER'],
          'units': ['book'],
          'categories': ['Books'],
        },
        shopRoles: const [
          {
            'id': 1,
            'userId': 9,
            'userName': 'Kofi Storekeeper',
            'roleCode': 'SELLER',
            'active': true,
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-consignments')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prepare handover').last);
    await tester.pumpAndSettle();

    tester
        .widget<DropdownButtonFormField<int>>(
          find.byKey(const ValueKey('issue-stock-recipient')),
        )
        .onChanged!(9);
    tester
        .widget<DropdownButtonFormField<int>>(
          find.byKey(const ValueKey('issue-stock-item')),
        )
        .onChanged!(1);
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('issue-stock-quantity')),
      '13',
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('issue-stock-restriction')),
      findsOneWidget,
    );
    expect(find.textContaining('Only 12 book are available'), findsWidgets);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('issue-stock-submit')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('inventory action issues only a valid in-stock item', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 1,
          'currentUserName': 'Ama Admin',
          'isAdmin': true,
          'canBuy': true,
          'canAdjustInventory': false,
          'canConsign': true,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': false,
          'canManageRoles': true,
          'staff': [
            {'id': 9, 'name': 'Kofi Storekeeper'},
          ],
          'roleOptions': ['BUYER'],
          'units': ['book'],
          'categories': ['Books'],
        },
        shopRoles: const [
          {
            'id': 1,
            'userId': 9,
            'userName': 'Kofi Storekeeper',
            'roleCode': 'SELLER',
            'active': true,
          },
        ],
        items: [
          {
            'id': 1,
            'name': 'Exercise Book',
            'displayName': 'Exercise Book · 80 pages',
            'sku': 'EXB-80',
            'category': 'Books',
            'unitOfMeasure': 'book',
            'costPrice': 6,
            'sellingPrice': 8,
            'centralQuantity': 12,
            'availableQuantity': 12,
            'totalOnHand': 12,
            'unassignedQuantity': 12,
            'heldQuantity': 0,
            'totalReservedQuantity': 0,
            'lowStockThreshold': 3,
            'active': true,
            'version': 0,
          },
          {
            'id': 2,
            'name': 'Pencil',
            'displayName': 'Pencil',
            'sku': 'PEN-1',
            'category': 'Stationery',
            'unitOfMeasure': 'piece',
            'costPrice': 1,
            'sellingPrice': 2,
            'centralQuantity': 0,
            'availableQuantity': 0,
            'totalOnHand': 4,
            'unassignedQuantity': 0,
            'heldQuantity': 4,
            'totalReservedQuantity': 0,
            'lowStockThreshold': 2,
            'active': true,
            'version': 0,
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Inventory'))
        .onSelected!(true);
    await tester.pumpAndSettle();

    tester
        .state<PopupMenuButtonState<String>>(
          find.byKey(const ValueKey('shop-inventory-actions-1')),
        )
        .showButtonMenu();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prepare handover').last);
    await tester.pumpAndSettle();

    expect(find.text('Prepare stock handover'), findsOneWidget);
    expect(
      tester
          .widget<DropdownButtonFormField<int>>(
            find.byKey(const ValueKey('issue-stock-item')),
          )
          .initialValue,
      1,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    tester
        .state<PopupMenuButtonState<String>>(
          find.byKey(const ValueKey('shop-inventory-actions-2')),
        )
        .showButtonMenu();
    await tester.pumpAndSettle();
    expect(
      find.text('Prepare handover — none available in central store'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<PopupMenuItem<String>>(
            find.ancestor(
              of: find.text(
                'Prepare handover — none available in central store',
              ),
              matching: find.byType(PopupMenuItem<String>),
            ),
          )
          .enabled,
      isFalse,
    );
  });

  testWidgets('stock issue requires a final confirmation with its effect', (
    tester,
  ) async {
    Map<String, dynamic>? issued;
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 1,
          'currentUserName': 'Ama Admin',
          'isAdmin': true,
          'canBuy': true,
          'canAdjustInventory': false,
          'canConsign': true,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': false,
          'canManageRoles': true,
          'staff': [
            {'id': 9, 'name': 'Kofi Storekeeper'},
          ],
          'roleOptions': ['SELLER'],
          'units': ['book'],
          'categories': ['Books'],
        },
        shopRoles: const [
          {
            'id': 1,
            'userId': 9,
            'userName': 'Kofi Storekeeper',
            'roleCode': 'SELLER',
            'active': true,
          },
        ],
        onStockIssued: (input) => issued = input,
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-consignments')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prepare handover').last);
    await tester.pumpAndSettle();

    tester
        .widget<DropdownButtonFormField<int>>(
          find.byKey(const ValueKey('issue-stock-recipient')),
        )
        .onChanged!(9);
    tester
        .widget<DropdownButtonFormField<int>>(
          find.byKey(const ValueKey('issue-stock-item')),
        )
        .onChanged!(1);
    await tester.enterText(
      find.byKey(const ValueKey('issue-stock-quantity')),
      '3',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('issue-stock-submit')));
    await tester.pumpAndSettle();

    expect(find.text('Prepare this handover?'), findsOneWidget);
    expect(
      find.text(
        'Reserve 3 book of Exercise Book · 80 pages for Kofi Storekeeper?',
      ),
      findsOneWidget,
    );
    expect(find.text('Available stock after reservation'), findsOneWidget);
    expect(find.text('12 → 9 book'), findsOneWidget);
    expect(issued, isNull);

    await tester.tap(find.byKey(const ValueKey('confirm-stock-issue')));
    await tester.pumpAndSettle();
    expect(issued, isNotNull);
    expect(issued!['sellerId'], 9);
    expect(issued!['itemId'], 1);
    expect(issued!['quantity'], 3);
  });

  testWidgets('stock recipient confirms physical receipt in a popup', (
    tester,
  ) async {
    final answered = <Map<String, dynamic>>[];
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 9,
          'currentUserName': 'Kofi Storekeeper',
          'isAdmin': false,
          'canBuy': false,
          'canConsign': false,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': true,
          'canManageRoles': false,
          'staff': <dynamic>[],
          'roleOptions': <dynamic>[],
          'units': ['book'],
          'categories': ['Books'],
        },
        consignments: [
          {
            'id': 5,
            'holderId': 9,
            'sellerName': 'Kofi Storekeeper',
            'itemName': 'Exercise Book · 80 pages',
            'unitOfMeasure': 'book',
            'status': 'PENDING_ACCEPTANCE',
            'assignedQuantity': 4,
            'soldQuantity': 0,
            'reservedQuantity': 0,
            'availableQuantity': 0,
            'remainingQuantity': 4,
            'version': 0,
          },
        ],
        onStockIssueAnswered: answered.add,
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'seller');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-consignments')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    final problemAction = find.byKey(const ValueKey('shop-handover-problem-5'));
    final receiptAction = find.byKey(const ValueKey('shop-handover-confirm-5'));
    expect(find.text('Awaiting your receipt'), findsOneWidget);
    expect(problemAction, findsOneWidget);
    expect(receiptAction, findsOneWidget);
    expect(
      tester.getRect(problemAction).right,
      lessThan(tester.getRect(receiptAction).left),
    );
    expect(
      tester.getCenter(problemAction).dy,
      closeTo(tester.getCenter(receiptAction).dy, 1),
    );
    tester.widget<OutlinedButton>(problemAction).onPressed!();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Report problem'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a reason'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'What is wrong?'),
      'One book missing',
    );
    await tester.pumpAndSettle();
    expect(find.text('Enter a reason'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Back').last);
    await tester.pumpAndSettle();
    expect(answered, isEmpty);
    final openReceipt = tester
        .widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Confirm receipt'),
        )
        .onPressed!;
    openReceipt();
    openReceipt();
    await tester.pumpAndSettle();

    expect(find.text('Confirm stock received?'), findsOneWidget);
    expect(find.text('4 book · Exercise Book · 80 pages'), findsOneWidget);
    expect(
      find.textContaining('physically received and counted this stock'),
      findsOneWidget,
    );
    final quantity = find.byKey(const ValueKey('stock-receipt-quantity'));
    final possession = find.byKey(const ValueKey('stock-receipt-possession'));
    final submit = find.byKey(const ValueKey('confirm-stock-received'));
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    final editable = find.descendant(
      of: quantity,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
    final quantityPosition = tester.getTopLeft(quantity);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '4',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
    // Enter another digit without refocusing the quantity field.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '40',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(quantity).controller?.text, '40');
    expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
    expect(tester.getTopLeft(quantity), quantityPosition);
    expect(find.text('Received quantity must be exactly 4'), findsOneWidget);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '4',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Received quantity must be exactly 4'), findsNothing);
    expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    tester.widget<CheckboxListTile>(possession).onChanged!(true);
    await tester.pumpAndSettle();
    await tester.enterText(quantity, '3');
    await tester.pumpAndSettle();
    expect(find.text('Received quantity must be exactly 4'), findsOneWidget);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    expect(answered, isEmpty);
    await tester.enterText(quantity, '4');
    await tester.pumpAndSettle();
    expect(find.text('Received quantity must be exactly 4'), findsNothing);
    final confirm = tester.widget<FilledButton>(submit).onPressed!;
    confirm();
    confirm();
    await tester.pumpAndSettle();
    expect(find.text('Confirm stock received?'), findsNothing);
    expect(answered.single['receivedQuantity'], 4);
    expect(answered.single['itemsInRecipientPossession'], isTrue);
    expect(problemAction, findsNothing);
    expect(receiptAction, findsNothing);
    expect(find.text('Receipt confirmed'), findsOneWidget);
    final stockActions = find.byKey(const ValueKey('shop-stock-actions-5'));
    expect(stockActions, findsOneWidget);
    await tester.tap(stockActions);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Return items'));
    await tester.pumpAndSettle();
    expect(find.text('Hand back unsold stock'), findsOneWidget);
  });

  testWidgets('pending handover actions stay on the first page of My stock', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(500, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 9,
          'currentUserName': 'Kofi Storekeeper',
          'isAdmin': false,
          'canHoldStock': true,
        },
        consignments: [
          for (var id = 1; id <= 12; id++)
            {
              'id': id,
              'holderId': 9,
              'sellerName': 'Kofi Storekeeper',
              'itemName': 'Book $id',
              'status': 'ACTIVE',
              'assignedQuantity': 4,
              'soldQuantity': 0,
              'availableQuantity': 4,
            },
          {
            'id': 20,
            'holderId': 9,
            'sellerName': 'Kofi Storekeeper',
            'itemName': 'Z Pencil',
            'status': 'PENDING_ACCEPTANCE',
            'assignedQuantity': 4,
            'soldQuantity': 0,
            'availableQuantity': 0,
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'seller');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-consignments')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(find.text('Z Pencil'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('shop-handover-problem-20')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('shop-handover-confirm-20')),
      findsOneWidget,
    );
    expect(
      tester
          .getRect(find.byKey(const ValueKey('shop-handover-confirm-20')))
          .right,
      lessThanOrEqualTo(500),
    );
  });

  testWidgets('sale accepts a staff member as the buyer', (tester) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 7,
          'currentUserName': 'Ama Seller',
          'isAdmin': false,
          'canBuy': false,
          'canConsign': false,
          'canSell': true,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': true,
          'canManageRoles': false,
          'roles': ['SELLER'],
          'staff': [
            {'id': 8, 'name': 'Yaw Teacher'},
          ],
        },
        consignments: [
          {
            'id': 11,
            'holderId': 7,
            'holderName': 'Ama Seller',
            'itemId': 1,
            'itemName': 'Exercise Book',
            'status': 'ACTIVE',
            'availableQuantity': 5,
            'sellingPrice': 8,
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'seller');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sell and hand over now'));
    await tester.pumpAndSettle();

    tester
        .widget<DropdownButtonFormField<String>>(
          find.byKey(const ValueKey('shop-buyer-type')),
        )
        .onChanged!('STAFF');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-staff-buyer')), findsNothing);
    expect(
      find.byKey(const ValueKey('shop-staff-buyer-search')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('shop-staff-buyer-search')),
      'Yaw',
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('shop-staff-suggestions')),
      findsOneWidget,
    );
    await tester.tap(find.text('Yaw Teacher'));
    await tester.pump();
    expect(find.text('Staff member selected'), findsOneWidget);
  });

  testWidgets('student search suggests matches as the cashier types', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 7,
          'currentUserName': 'Ama Seller',
          'isAdmin': false,
          'canBuy': false,
          'canConsign': false,
          'canSell': true,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': true,
          'canManageRoles': false,
          'roles': ['SELLER'],
          'staff': [],
        },
        consignments: [
          {
            'id': 11,
            'holderId': 7,
            'holderName': 'Ama Seller',
            'itemId': 1,
            'itemName': 'Exercise Book',
            'status': 'ACTIVE',
            'availableQuantity': 5,
            'sellingPrice': 8,
          },
        ],
        studentDirectory: [
          {
            'name': 'Ama Boateng',
            'customStudentId': 'STU-100',
            'className': 'Basic 3',
            'section': 'Section 1',
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'seller');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sell and hand over now'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('shop-student-buyer-search')),
      'Ama',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('shop-student-suggestions')),
      findsOneWidget,
    );
    expect(find.text('Ama Boateng'), findsOneWidget);
    expect(find.textContaining('STU-100'), findsOneWidget);
    await tester.tap(find.text('Ama Boateng'));
    await tester.pump();
    expect(find.text('Selected · STU-100'), findsOneWidget);
  });

  testWidgets('an unmatched typed staff name remains usable as the buyer', (
    tester,
  ) async {
    Map<String, dynamic>? submitted;
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 7,
          'currentUserName': 'Ama Seller',
          'isAdmin': false,
          'canBuy': false,
          'canConsign': false,
          'canSell': true,
          'canTakePayment': false,
          'canRelease': false,
          'canHoldStock': true,
          'canManageRoles': false,
          'roles': ['SELLER'],
          'staff': [
            {'id': 8, 'name': 'Yaw Teacher'},
          ],
        },
        consignments: [
          {
            'id': 11,
            'holderId': 7,
            'holderName': 'Ama Seller',
            'itemId': 1,
            'itemName': 'Exercise Book',
            'status': 'ACTIVE',
            'availableQuantity': 5,
            'sellingPrice': 8,
          },
        ],
        onSaleSaved: (input) => submitted = input,
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'seller');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sell and hand over now'));
    await tester.pumpAndSettle();
    tester
        .widget<DropdownButtonFormField<String>>(
          find.byKey(const ValueKey('shop-buyer-type')),
        )
        .onChanged!('STAFF');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shop-staff-buyer-search')),
      'Visiting Coach',
    );
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('shop-sale-item-search-0')),
      'Exercise',
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('shop-sale-item-suggestions-0')),
      findsOneWidget,
    );
    final option = find.descendant(
      of: find.byKey(const ValueKey('shop-sale-item-suggestions-0')),
      matching: find.text('Exercise Book'),
    );
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pump();
    await tester.ensureVisible(find.text('Record payment and release'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record payment and release'));
    await tester.pumpAndSettle();

    expect(submitted?['buyerType'], 'STAFF');
    expect(submitted?['buyerUserId'], isNull);
    expect(submitted?['buyerName'], 'Visiting Coach');
  });

  testWidgets(
    'release-only seller can receive stock and release paid orders without selling',
    (tester) async {
      await tester.pumpWidget(
        appWith({
          'currentUserId': 3,
          'currentUserName': 'Stock attendant',
          'canReceiveStock': true,
          'canHoldStock': true,
          'canRelease': true,
          'canSell': false,
          'canTakePayment': false,
          'canSellAnyStock': false,
          'roles': ['STOCK_HOLDER'],
          'staff': [],
        }),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shop-open-manager-workspace')),
        findsNothing,
      );
      await openWorkspace(tester, 'seller');
      expect(find.text('Release-only seller'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-tab-consignments')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shop-tab-release')), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-tab-sell')), findsNothing);
      expect(find.byKey(const ValueKey('shop-tab-sales')), findsNothing);
      expect(find.byKey(const ValueKey('shop-tab-remittances')), findsNothing);
      expect(find.byKey(const ValueKey('shop-tab-accounts')), findsOneWidget);
    },
  );

  testWidgets(
    'delegated office manager can manage shop without collecting payments',
    (tester) async {
      final changes = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 7,
            'currentUserName': 'Shop administrator',
            'isAdmin': false,
            'canManageShop': true,
            'canManageRoles': true,
            'canAssignManagers': false,
            'canBuy': true,
            'canConsign': true,
            'canSell': false,
            'canSellAnyStock': false,
            'roles': ['SHOP_MANAGER'],
            'staff': [
              {
                'id': 7,
                'name': 'Shop administrator',
                'schoolRole': 'CLASS_TEACHER',
              },
            ],
          },
          shopRoles: [
            {
              'id': 1,
              'userId': 7,
              'userName': 'Shop administrator',
              'roleCode': 'SHOP_MANAGER',
              'active': true,
            },
          ],
          onSellerChanged: changes.add,
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      expect(find.text('Shop Office'), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-tab-catalog')), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-tab-accounts')), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-tab-sell')), findsNothing);
      expect(find.byKey(const ValueKey('shop-tab-staff')), findsOneWidget);
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-staff')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      final edit = find.byKey(const ValueKey('shop-edit-permissions-7'));
      await tester.ensureVisible(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      final manager = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('shop-staff-manager-permission')),
      );
      expect(manager.value, isTrue);
      expect(manager.onChanged, isNull);
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('shop-staff-cashier-permission')),
          )
          .onChanged!(true);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('shop-save-staff-permissions')),
      );
      await tester.pumpAndSettle();
      expect(changes.single, {
        'userId': 7,
        'roleCode': 'CASHIER',
        'active': true,
      });
    },
  );

  testWidgets(
    'cashier selects stock from two sellers in one payment and receipt',
    (tester) async {
      Map<String, dynamic>? submitted;
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 6,
            'currentUserName': 'Ama Cashier',
            'schoolName': 'Sunrise Academy',
            'isAdmin': false,
            'canBuy': false,
            'canConsign': false,
            'canSell': false,
            'canTakePayment': true,
            'canRelease': false,
            'canHoldStock': false,
            'canManageRoles': false,
            'roles': ['CASHIER'],
            'staff': [],
          },
          consignments: [
            {
              'id': 11,
              'holderId': 9,
              'holderName': 'Kofi Storekeeper',
              'locationName': 'Main store',
              'itemId': 1,
              'itemName': 'Exercise Book · 80 pages',
              'status': 'ACTIVE',
              'availableQuantity': 25,
              'sellingPrice': 8,
            },
            {
              'id': 12,
              'holderId': 10,
              'holderName': 'Esi Storekeeper',
              'locationName': 'Annex store',
              'itemId': 1,
              'itemName': 'Exercise Book · 80 pages',
              'status': 'ACTIVE',
              'availableQuantity': 14,
              'sellingPrice': 8,
            },
          ],
          onSaleSaved: (input) => submitted = input,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shop-open-seller-workspace')),
        findsNothing,
      );
      await openWorkspace(tester, 'manager');
      expect(find.widgetWithText(ChoiceChip, 'Inventory'), findsNothing);
      expect(
        find.widgetWithText(ChoiceChip, 'My cash remittances'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ChoiceChip, 'Reconciliation'), findsOneWidget);
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-accounts')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.text('My account'), findsOneWidget);
      expect(find.text('Staff accounts'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Receive payment'), findsNothing);
      expect(find.byKey(const ValueKey('shop-tab-sell')), findsNothing);
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shop-sell-immediate')), findsNothing);
      expect(find.byKey(const ValueKey('shop-sell-collection')), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Take payment'), findsNothing);
      expect(
        find.byKey(const ValueKey('shop-receive-payment')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('shop-receive-payment')));
      await tester.pumpAndSettle();
      expect(find.text('Sell for later collection'), findsWidgets);
      expect(
        find.byKey(const ValueKey('shop-collection-holder')),
        findsNothing,
      );
      final search = find.byKey(const ValueKey('shop-sale-item-search-0'));
      await tester.enterText(search, 'Exercise');
      await tester.pumpAndSettle();
      expect(find.text('14 available'), findsOneWidget);
      expect(find.text('25 available'), findsOneWidget);
      expect(find.text('Esi Storekeeper'), findsOneWidget);
      expect(find.text('Kofi Storekeeper'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('shop-sale-item-option-11')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shop-sale-quantity-11')),
        '2',
      );
      await tester.pump();
      await tester.tap(find.text('Add another item'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(search).controller!.text, isEmpty);
      expect(find.text('Kofi Storekeeper · GHS 8.00 each'), findsOneWidget);
      await tester.enterText(search, '80 pages');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-sale-item-option-12')));
      await tester.pumpAndSettle();
      expect(find.text('Kofi Storekeeper · GHS 8.00 each'), findsOneWidget);
      expect(find.text('Esi Storekeeper · GHS 8.00 each'), findsOneWidget);
      expect(find.text('GHS 24.00'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('shop-student-buyer-search')),
        'Ama Customer',
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Receive payment and create token'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Receive payment and create token'));
      await tester.pumpAndSettle();

      expect(submitted?['lines'], [
        {
          'itemId': 1,
          'consignmentId': 11,
          'stockHolderId': 9,
          'quantity': 2,
          'expectedUnitPrice': 8,
        },
        {
          'itemId': 1,
          'consignmentId': 12,
          'stockHolderId': 10,
          'quantity': 1,
          'expectedUnitPrice': 8,
        },
      ]);

      expect(find.text('Payment received'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-receipt-preview')),
        findsOneWidget,
      );
      expect(find.text('Sunrise Academy'), findsOneWidget);
      expect(find.text('SHOP-TEST-1'), findsOneWidget);
      expect(find.text('Ama Customer'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('shop-receipt-preview')),
          matching: find.text('Exercise Book · 80 pages'),
        ),
        findsNWidgets(2),
      );
      expect(find.text('Kofi Storekeeper · Main store'), findsOneWidget);
      expect(find.text('Esi Storekeeper · Annex store'), findsOneWidget);
      expect(find.text('Awaiting collection'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('shop-receipt-total')), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-receipt-token')), findsOneWidget);
      expect(
        find.textContaining('Show this token to each seller'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shop-share-receipt')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-download-receipt')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shop-print-receipt')), findsOneWidget);
    },
  );

  test(
    'receipt groups items by pickup point and keeps refunds on the correct line',
    () {
      final sections = shopReceiptSections({
        'status': 'PARTIALLY_REFUNDED',
        'splitCollection': true,
        'sale': {
          'lines': [
            for (final item in ['Pencil', 'Eraser', 'Pencil'])
              {
                'itemName': item,
                'holderId': 4,
                'holderName': 'Kofi',
                'locationName': 'Main store',
                'unitPrice': 5,
                'quantity': 1,
                'refundedAmount': item == 'Eraser' ? 5 : 0,
                'releasedAt': '2026-12-25T12:00:00',
              },
            {
              'itemName': 'Pencil',
              'holderId': 5,
              'holderName': 'Vivian',
              'locationName': 'Primary block',
              'unitPrice': 5,
              'quantity': 1,
              'releasedAt': '2026-12-25T12:00:00',
            },
          ],
        },
      });
      expect(sections.map((s) => s.heading), [
        'Kofi · Main store',
        'Vivian · Primary block',
      ]);
      expect(sections.first.lines.first['quantity'], 2);
      expect(
        shopReceiptLineRefund(sections.first.lines.last),
        'Refunded GHS 5.00',
      );
      expect(shopReceiptLineRefund(sections.last.lines.single), isEmpty);
    },
  );

  test('shop receipt PDF contains a complete printable document', () async {
    final bytes = await buildShopReceiptPdf(
      schoolName: 'Sunrise Academy',
      receipt: {
        'reference': 'SHOP-20260904-000101',
        'status': 'PENDING_COLLECTION',
        'pickupToken': '482913',
        'issuedAt': '2026-09-04T14:41:00',
        'cashierName': 'Ama Cashier',
        'cashierId': 6,
        'custodianName': 'Kofi Storekeeper',
        'sale': {
          'buyerName': 'Ama Customer',
          'paymentMethod': 'CASH',
          'totalAmount': 24,
          'lines': [
            {
              'itemName': 'Exercise Book · 80 pages',
              'quantity': 3,
              'unitPrice': 8,
              'lineTotal': 24,
            },
          ],
        },
      },
    );

    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  testWidgets(
    'cashier can reopen an outstanding receipt outside the sales date filter',
    (tester) async {
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 6,
            'currentUserName': 'Cashier',
            'canTakePayment': true,
            'roles': ['CASHIER'],
          },
          sales: [],
          receipts: [
            {
              'id': 20,
              'reference': 'SHOP-OLD-COLLECTION',
              'pickupToken': '642519',
              'status': 'PENDING_COLLECTION',
              'cashierName': 'Cashier',
              'cashierId': 6,
              'issuedAt': '2025-09-04T14:41:00',
              'version': 0,
              'sale': {
                'id': 30,
                'buyerName': 'Yaw Teacher',
                'paymentMethod': 'CASH',
                'totalAmount': 16,
                'lines': [
                  {
                    'itemName': 'Exercise Book',
                    'quantity': 2,
                    'unitPrice': 8,
                    'lineTotal': 16,
                  },
                ],
              },
            },
            {
              'id': 21,
              'reference': 'SHOP-OTHER-COLLECTION',
              'status': 'PENDING_COLLECTION',
              'cashierId': 7,
              'sale': {'id': 31, 'lines': []},
            },
          ],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      expect(find.byKey(const ValueKey('shop-tab-sell')), findsNothing);
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shop-receive-payment')),
        findsOneWidget,
      );
      expect(
        find.text('Pending collections outside this period'),
        findsOneWidget,
      );
      expect(find.text('SHOP-OLD-COLLECTION'), findsOneWidget);
      expect(find.text('SHOP-OTHER-COLLECTION'), findsNothing);
      final open = find.byKey(const ValueKey('shop-open-receipt-20'));
      tester.widget<TextButton>(open).onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('642519'), findsOneWidget);
    },
  );

  for (final sellerView in [false, true]) {
    testWidgets(
      '${sellerView ? 'Seller' : 'Cashier'} can reopen a receipt and its token',
      (tester) async {
        await tester.pumpWidget(
          appWith(
            {
              'currentUserId': 6,
              'currentUserName': 'Ama Cashier',
              'isAdmin': false,
              'canBuy': false,
              'canConsign': false,
              'canSell': sellerView,
              'canTakePayment': true,
              'canRelease': sellerView,
              'canHoldStock': sellerView,
              'canManageRoles': false,
              'roles': [sellerView ? 'SELLER' : 'CASHIER'],
              'staff': [],
            },
            receipts: [
              {
                'id': 20,
                'reference': 'SHOP-20260901-000020',
                'pickupToken': '642519',
                'status': 'PENDING_COLLECTION',
                'cashierName': 'Ama Cashier',
                'cashierId': 6,
                'issuedAt': '2026-09-04T14:41:00',
                'version': 0,
                'sale': {
                  'id': 30,
                  'buyerType': 'STAFF',
                  'buyerName': 'Yaw Teacher',
                  'paymentMethod': 'CASH',
                  'totalAmount': 16,
                  'lines': [
                    {
                      'itemId': 1,
                      'itemName': 'Exercise Book',
                      'quantity': 2,
                      'unitPrice': 8,
                      'lineTotal': 16,
                    },
                  ],
                },
              },
            ],
          ),
        );
        await tester.pumpAndSettle();
        await openWorkspace(tester, sellerView ? 'seller' : 'manager');
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
            .onSelected!(true);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ChoiceChip, 'Take payment'), findsNothing);
        expect(find.text('Sales history'), findsOneWidget);
        if (sellerView) {
          expect(find.byKey(const ValueKey('shop-tab-sell')), findsNothing);
          expect(
            find.byKey(const ValueKey('shop-receive-payment')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('shop-sell-immediate')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('shop-sell-collection')),
            findsOneWidget,
          );
          expect(
            find.text('Pending collections outside this period'),
            findsNothing,
          );
          expect(find.text('My issued receipts'), findsNothing);
        } else {
          expect(find.byKey(const ValueKey('shop-tab-sell')), findsNothing);
          expect(
            find.text('Pending collections outside this period'),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('shop-receive-payment')),
            findsOneWidget,
          );
        }
        final paymentTable = tester.widget<DataTable>(
          find.byKey(const ValueKey('shop-sales-table')),
        );
        expect(paymentTable.sortColumnIndex, 0);
        expect(paymentTable.sortAscending, isFalse);
        expect(find.text('04 Sep 2026'), findsOneWidget);
        expect(find.text('2:41 PM'), findsOneWidget);
        expect(find.text('Cash'), findsOneWidget);
        expect(find.text('SHOP-20260901-000020'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('shop-sales-table-sort-date')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('shop-sales-table-sort-date')),
        );
        await tester.pump();
        expect(
          tester
              .widget<DataTable>(find.byKey(const ValueKey('shop-sales-table')))
              .sortAscending,
          isTrue,
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('shop-view-sale-receipt-30')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('shop-view-sale-receipt-30')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('shop-receipt-preview')),
          findsOneWidget,
        );
        expect(find.text('Yaw Teacher'), findsWidgets);
        expect(find.text('Paid · Awaiting collection'), findsOneWidget);
        expect(find.text('642519'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('shop-receipt-token')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('shop-print-receipt')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('shop-download-receipt')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('shop-share-receipt')),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'shop refreshes refund pending, partial and full payment statuses',
    (tester) async {
      final sale = <String, dynamic>{
        'id': 40,
        'receiptReference': 'SHOP-REFUND-40',
        'buyerName': 'Customer',
        'processedBy': 1,
        'paymentMethod': 'CASH',
        'status': 'REFUND_PENDING',
        'totalAmount': 16,
        'refundedAmount': 0,
        'netAmount': 16,
        'lines': [],
        'createdAt': '2026-12-21T10:00:00',
      };
      final returned = <String, dynamic>{
        'id': 60,
        'saleId': 40,
        'receiptReference': 'SHOP-REFUND-40',
        'buyerName': 'Customer',
        'requestType': 'CUSTOMER_RETURN',
        'outcome': 'REFUND',
        'refundAmount': 8,
        'status': 'REFUND_PENDING',
        'refundStatus': 'REFUND_PENDING',
        'saleTotal': 16,
        'saleRefundedAmount': 0,
        'requestedBy': 1,
        'lines': [],
      };
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 1,
            'currentUserName': 'Admin',
            'isAdmin': true,
            'canBuy': true,
            'canManageRoles': true,
            'staff': [],
          },
          sales: [sale],
          readCustomerReturns: () => [returned],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.text('Refund pending'), findsOneWidget);
      sale.addAll({
        'status': 'PARTIALLY_REFUNDED',
        'refundedAmount': 8,
        'netAmount': 8,
      });
      returned.addAll({
        'status': 'COMPLETED',
        'refundStatus': 'PARTIALLY_REFUNDED',
        'saleRefundedAmount': 8,
      });
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text('Partially refunded'), findsOneWidget);
      expect(find.text('Refund pending'), findsNothing);
      sale.addAll({'status': 'REFUNDED', 'refundedAmount': 16, 'netAmount': 0});
      returned.addAll({'refundStatus': 'REFUNDED', 'saleRefundedAmount': 16});
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text('Fully refunded'), findsOneWidget);
      expect(find.text('Partially refunded'), findsNothing);
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-returns')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      expect(find.text('Fully refunded'), findsOneWidget);
      final table = tester.widget<DataTable>(
        find.byKey(const ValueKey('shop-customer-returns-table')),
      );
      table.rows.single.cells.first.onTap!();
      await tester.pumpAndSettle();
      final refundSummary = find.byKey(
        const ValueKey('shop-refund-amount-summary'),
      );
      expect(
        find.descendant(of: refundSummary, matching: find.text('Paid refund')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: refundSummary, matching: find.text('GHS 8.00')),
        findsOneWidget,
      );
      expect(find.text('Refunded to date: GHS 16.00'), findsOneWidget);
    },
  );

  test('receipt labels distinguish the three refund statuses', () {
    expect(
      shopReceiptStatusLabel({'status': 'REFUND_PENDING'}),
      'Refund pending',
    );
    expect(
      shopReceiptStatusLabel({'status': 'PARTIALLY_REFUNDED'}),
      'Partially refunded',
    );
    expect(shopReceiptStatusLabel({'status': 'REFUNDED'}), 'Fully refunded');
  });

  testWidgets(
    'cashier cannot start a return for goods released by another seller',
    (tester) async {
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 1,
            'currentUserName': 'Cashier',
            'canSellAnyStock': true,
            'canTakePayment': true,
            'roles': ['CASHIER'],
          },
          receipts: [
            {
              'id': 20,
              'reference': 'SHOP-PAID-30',
              'cashierId': 1,
              'custodianId': 6,
              'redeemedBy': 6,
              'status': 'COLLECTED',
              'sale': {
                'id': 30,
                'processedBy': 1,
                'buyerName': 'Customer',
                'status': 'COLLECTED',
                'totalAmount': 8,
                'lines': [
                  {
                    'id': 31,
                    'itemId': 1,
                    'itemName': 'Book',
                    'quantity': 1,
                    'returnableQuantity': 1,
                    'unitPrice': 8,
                    'lineTotal': 8,
                  },
                ],
              },
            },
          ],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      tester
          .widget<TextButton>(find.byKey(const ValueKey('shop-open-sale-30')))
          .onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('Sale details'), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-start-return-30')), findsNothing);
    },
  );

  testWidgets('release-only seller starts customer return from released goods', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 1,
          'currentUserName': 'Stock holder',
          'isAdmin': false,
          'canBuy': false,
          'canSellAnyStock': false,
          'roles': ['STOCK_HOLDER'],
          'canTakePayment': false,
          'canRelease': true,
          'canReceiveStock': true,
          'canHoldStock': true,
          'returnApprovers': [
            {'id': 2, 'name': 'Kofi Reviewer'},
          ],
          'staff': [],
        },
        receipts: [
          {
            'id': 20,
            'reference': 'SHOP-20260903-000030',
            'status': 'COLLECTED',
            'cashierId': 6,
            'custodianId': 1,
            'redeemedBy': 1,
            'sale': {
              'id': 30,
              'receiptReference': 'SHOP-20260903-000030',
              'buyerName': 'Ama Customer',
              'studentName': 'Ama Customer',
              'modelType': 'STORE_COLLECTION',
              'processedByName': 'Ama Cashier',
              'processedBy': 6,
              'paymentMethod': 'CASH',
              'status': 'COLLECTED',
              'totalAmount': 8,
              'profit': 2,
              'createdAt': [2026, 9, 3, 9, 0, 0],
              'lines': [
                {
                  'id': 31,
                  'itemId': 1,
                  'itemName': 'Exercise Book',
                  'quantity': 1,
                  'returnableQuantity': 1,
                  'unitPrice': 8,
                  'lineTotal': 8,
                },
              ],
            },
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'seller');
    expect(find.byKey(const ValueKey('shop-tab-sales')), findsNothing);
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-release')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    tester
        .widget<TextButton>(
          find.byKey(const ValueKey('shop-released-details-receipt-20')),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-start-return-30')));
    await tester.pumpAndSettle();
    expect(find.text('Request customer return'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('customer-return-reason')),
      'Wrong exercise book',
    );
    expect(
      find.text(
        'Replacement stock is unavailable for this quantity. Choose Refund or Return only.',
      ),
      findsOneWidget,
    );
    tester
        .widget<CheckboxListTile>(
          find.byKey(const ValueKey('customer-return-received')),
        )
        .onChanged!(true);
    await tester.pumpAndSettle();
    tester
        .widget<FilledButton>(
          find.byKey(const ValueKey('customer-return-submit')),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-returns')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(find.text('Ama Customer'), findsOneWidget);
    expect(find.text('Pending Approval'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'My returns (1)'), findsOneWidget);
    expect(find.text('GHS 8.00'), findsOneWidget);
    tester
        .widget<DataTable>(
          find.byKey(const ValueKey('shop-customer-returns-table')),
        )
        .rows
        .single
        .cells
        .first
        .onTap!();
    await tester.pumpAndSettle();
    final refundSummary = find.byKey(
      const ValueKey('shop-refund-amount-summary'),
    );
    expect(refundSummary, findsOneWidget);
    expect(
      find.descendant(
        of: refundSummary,
        matching: find.text('Requested refund'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: refundSummary, matching: find.text('GHS 8.00')),
      findsOneWidget,
    );
    expect(find.text('Approved refund'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-release')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    tester
        .widget<TextButton>(
          find.byKey(const ValueKey('shop-released-details-receipt-20')),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('0 available to return'), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-start-return-30')), findsNothing);
  });

  for (final outcome in ['REPLACEMENT', 'RETURN_ONLY']) {
    testWidgets('customer return supports $outcome', (tester) async {
      Map<String, dynamic>? submitted;
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 6,
            'currentUserName': 'Seller',
            'isAdmin': false,
            'canSellAnyStock': false,
            'canTakePayment': outcome == 'RETURN_ONLY',
            'canSell': outcome == 'RETURN_ONLY',
            'canRelease': true,
            'canReceiveStock': true,
            'canHoldStock': true,
            'roles': [outcome == 'RETURN_ONLY' ? 'SELLER' : 'STOCK_HOLDER'],
            'returnApprovers': [
              {'id': 2, 'name': 'Reviewer'},
            ],
            'staff': [],
          },
          receipts: [
            {
              'id': 20,
              'reference': 'SHOP-RETURN-30',
              'status': 'COLLECTED',
              'cashierId': outcome == 'RETURN_ONLY' ? 6 : 1,
              'custodianId': 6,
              'redeemedBy': 6,
              'sale': {
                'id': 30,
                'buyerName': 'Customer',
                'processedBy': outcome == 'RETURN_ONLY' ? 6 : 1,
                'paymentMethod': 'CASH',
                'status': 'COLLECTED',
                'modelType': outcome == 'RETURN_ONLY'
                    ? 'IMMEDIATE_RELEASE'
                    : 'STORE_COLLECTION',
                'totalAmount': 8,
                'createdAt': [2026, 9, 3, 9, 0, 0],
                'lines': [
                  {
                    'id': 31,
                    'itemId': 1,
                    'itemName': 'Book',
                    'quantity': 1,
                    'returnableQuantity': 1,
                    'unitPrice': 8,
                    'lineTotal': 8,
                  },
                ],
              },
            },
          ],
          replacementStock: [
            {
              'holderId': 9,
              'holderName': 'Stock holder',
              'availableQuantity': 3,
            },
          ],
          onReturnRequested: (body) => submitted = body,
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'seller');
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-release')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      tester
          .widget<TextButton>(
            find.byKey(const ValueKey('shop-released-details-receipt-20')),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-start-return-30')));
      await tester.pumpAndSettle();
      final outcomeField = find.byKey(
        const ValueKey('customer-return-outcome'),
      );
      await tester.ensureVisible(outcomeField);
      await tester.tap(outcomeField);
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .text(outcome == 'REPLACEMENT' ? 'Replacement' : 'Return only')
            .last,
      );
      await tester.pumpAndSettle();
      if (outcome == 'REPLACEMENT') {
        final holder = find.byKey(
          const ValueKey('customer-return-replacement-holder'),
        );
        await tester.ensureVisible(holder);
        await tester.tap(holder);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Stock holder · 3 available').last);
        await tester.pumpAndSettle();
      }
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('customer-return-received')),
          )
          .onChanged!(true);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('customer-return-reason')),
        'Returned item',
      );
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('customer-return-submit')),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      expect(submitted?['outcome'], outcome);
      expect(submitted?['itemsReceived'], true);
      expect(
        submitted?['replacementHolderId'],
        outcome == 'REPLACEMENT' ? 9 : null,
      );
    });
  }

  testWidgets(
    'stock holder releases an approved replacement using the customer token',
    (tester) async {
      Map<String, dynamic>? released;
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 9,
            'currentUserName': 'Stock holder',
            'canReceiveStock': true,
            'canHoldStock': true,
            'canRelease': true,
            'canSell': false,
            'roles': ['STOCK_HOLDER'],
            'staff': [],
          },
          customerReturns: [
            {
              'id': 70,
              'saleId': 30,
              'receiptReference': 'SHOP-TEST-70',
              'buyerName': 'Customer',
              'requestType': 'CUSTOMER_RETURN',
              'outcome': 'REPLACEMENT',
              'status': 'REPLACEMENT_PENDING',
              'requestedBy': 6,
              'replacementHolderId': 9,
              'replacementHolderName': 'Stock holder',
              'version': 1,
              'refundAmount': 0,
              'lines': [
                {'itemName': 'Book', 'quantity': 1},
              ],
            },
          ],
          onReplacementReleased: (body) => released = body,
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'seller');
      expect(
        find.widgetWithText(ChoiceChip, 'Release goods (1)'),
        findsOneWidget,
      );
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-release')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shop-open-release-goods')));
      await tester.pumpAndSettle();
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('release-replacement-70')),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      final submit = find.byKey(const ValueKey('confirm-replacement-release'));
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('replacement-token')),
        'REPL-ABC123',
      );
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('replacement-handed-over')),
          )
          .onChanged!(true);
      await tester.pumpAndSettle();
      tester.widget<FilledButton>(submit).onPressed!();
      await tester.pumpAndSettle();
      expect(released, {
        'version': 1,
        'token': 'REPL-ABC123',
        'itemsHandedOver': true,
      });
      expect(find.widgetWithText(ChoiceChip, 'Release goods'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-released-goods-table')),
        findsOneWidget,
      );
      expect(find.text('Replacement'), findsOneWidget);
    },
  );

  testWidgets('paid uncollected order can request cancellation approval', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 6,
          'currentUserName': 'Ama Cashier',
          'isAdmin': false,
          'canBuy': false,
          'canSellAnyStock': true,
          'roles': ['CASHIER'],
          'canTakePayment': true,
          'canRequestReturns': true,
          'returnApprovers': [
            {'id': 2, 'name': 'Kofi Reviewer'},
          ],
          'staff': [],
        },
        receipts: [
          {
            'id': 20,
            'reference': 'SHOP-20260903-000020',
            'pickupToken': '642519',
            'status': 'PENDING_COLLECTION',
            'cashierName': 'Ama Cashier',
            'cashierId': 6,
            'version': 0,
            'sale': {
              'id': 30,
              'buyerName': 'Yaw Teacher',
              'totalAmount': 16,
              'lines': [
                {
                  'itemId': 1,
                  'itemName': 'Exercise Book',
                  'quantity': 2,
                  'lineTotal': 16,
                },
              ],
            },
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('shop-view-sale-receipt-30')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-view-sale-receipt-30')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('shop-request-cancellation-20')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Request order cancellation'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Buyer cancelled');
    await tester.tap(find.widgetWithText(FilledButton, 'Submit for approval'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, 1000));
    await tester.pumpAndSettle();
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-returns')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(find.text('Cancel uncollected order'), findsOneWidget);
    expect(find.text('Pending Approval'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'My returns (1)'), findsOneWidget);
  });

  for (final canRecordPayment in [false, true]) {
    testWidgets(
      'approved shop refund uses the linked requisition ($canRecordPayment)',
      (tester) async {
        final payments = <Map<String, dynamic>>[];
        await tester.pumpWidget(
          appWith(
            {
              'currentUserId': 2,
              'currentUserName': 'Kofi Reviewer',
              'isAdmin': true,
              'canBuy': true,
              'canTakePayment': true,
              'canRecordRefundPayments': canRecordPayment,
              'staff': [],
            },
            onRefundPaid: payments.add,
            customerReturns: [
              {
                'id': 70,
                'saleId': 30,
                'receiptReference': 'SHOP-20260903-000030',
                'buyerName': 'Ama Customer',
                'requestType': 'CUSTOMER_RETURN',
                'status': 'PENDING_APPROVAL',
                'reason': 'Wrong exercise book',
                'requestedBy': 1,
                'requestedByName': 'Ama Cashier',
                'approverId': 2,
                'approverName': 'Kofi Reviewer',
                'requestedAt': [2026, 9, 3, 10, 0, 0],
                'refundAmount': 80,
                'version': 0,
                'lines': [
                  {
                    'itemName': 'Exercise Book',
                    'quantity': 10,
                    'condition': 'GOOD',
                    'lineTotal': 80,
                  },
                ],
              },
            ],
          ),
        );
        await tester.pumpAndSettle();
        await openWorkspace(tester, 'manager');
        expect(find.widgetWithText(ChoiceChip, 'Returns (1)'), findsOneWidget);
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-returns')))
            .onSelected!(true);
        await tester.pumpAndSettle();
        final approve = tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('shop-approve-return-70')),
            )
            .onPressed!;
        approve();
        approve();
        await tester.pumpAndSettle();
        expect(find.text('Approve return?'), findsOneWidget);
        expect(find.text('Refund to approve'), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Approve'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('shop-issue-refund-70')),
          findsNothing,
        );
        expect(find.widgetWithText(ChoiceChip, 'Returns (1)'), findsOneWidget);
        if (!canRecordPayment) {
          expect(find.text('Awaiting Accounting payment'), findsOneWidget);
          expect(find.text('Record paid refund'), findsNothing);
          return;
        }
        expect(payments, isEmpty);
        await tester.tap(find.byKey(const ValueKey('shop-record-refund-70')));
        await tester.pumpAndSettle();
        expect(find.text('Requisition REQ-SHOP-70'), findsOneWidget);
        expect(find.text('Main school account'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('accounting-refund-reference')),
          'BANK-70',
        );
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('accounting-refund-paid')),
            )
            .onChanged!(true);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('accounting-refund-submit')),
        );
        await tester.pumpAndSettle();
        expect(payments.single['reference'], 'BANK-70');
        expect(payments.single['amount'], 80);
        expect(find.text('Record paid refund'), findsNothing);
        expect(find.text('Fully refunded'), findsOneWidget);
      },
    );
  }

  testWidgets('store person counts a staff hand-back before stock returns', (
    tester,
  ) async {
    final received = <Map<String, dynamic>>[];
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 4,
          'currentUserName': 'Store Officer',
          'isAdmin': false,
          'canBuy': false,
          'canReceiveStaffReturns': true,
          'staff': [],
        },
        staffReturns: [
          {
            'id': 60,
            'holderId': 3,
            'holderName': 'Yaw Seller',
            'itemName': 'Exercise Book',
            'requestedQuantity': 2,
            'status': 'PENDING_RECEIPT',
            'requestedAt': [2026, 9, 3, 11, 0, 0],
            'version': 0,
          },
        ],
        onStaffReturnReceived: received.add,
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');
    expect(find.widgetWithText(ChoiceChip, 'Returns (1)'), findsOneWidget);
    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-returns')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(find.text('Customer returns and refunds'), findsOneWidget);
    expect(find.text('Staff stock hand-backs'), findsNothing);
    await tester.tap(find.text('Stock hand-backs (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Customer returns and refunds'), findsNothing);
    final problemAction = find.byKey(
      const ValueKey('shop-staff-return-problem-60'),
    );
    final receiptAction = find.byKey(
      const ValueKey('shop-receive-staff-return-60'),
    );
    expect(find.widgetWithText(OutlinedButton, 'Problem'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Confirm receipt'),
      findsOneWidget,
    );
    expect(
      tester.getRect(problemAction).right,
      lessThan(tester.getRect(receiptAction).left),
    );
    expect(
      tester.getCenter(problemAction).dy,
      closeTo(tester.getCenter(receiptAction).dy, 1),
    );
    tester.widget<FilledButton>(receiptAction).onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Quantity physically received'), findsOneWidget);
    expect(find.text('Expected quantity: 2'), findsOneWidget);
    final quantity = find.byKey(
      const ValueKey('staff-return-received-quantity'),
    );
    final submit = find.byKey(const ValueKey('staff-return-receive-submit'));
    expect(tester.widget<TextField>(quantity).controller?.text, isEmpty);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);

    for (final count in ['1', '3']) {
      await tester.enterText(quantity, count);
      await tester.pumpAndSettle();
      expect(find.text('Received quantity must be exactly 2'), findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      expect(received, isEmpty);
    }

    await tester.enterText(quantity, '2');
    await tester.pumpAndSettle();
    expect(find.text('Received quantity must be exactly 2'), findsNothing);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    tester
        .widget<CheckboxListTile>(
          find.byKey(const ValueKey('stock-receipt-possession')),
        )
        .onChanged!(true);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(received.single['receivedQuantity'], 2);
    expect(received.single['itemsInRecipientPossession'], isTrue);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Receipt confirmed'), findsOneWidget);
    expect(problemAction, findsNothing);
    expect(receiptAction, findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Returns'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
  });

  testWidgets(
    'a seller cannot receive their own hand-back but the store can receive another seller’s return',
    (tester) async {
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 4,
            'currentUserName': 'Store Officer',
            'isAdmin': true,
            'canBuy': true,
            'canReceiveStaffReturns': true,
            'canHoldStock': true,
          },
          staffReturns: [
            for (final holder in [4, 5])
              {
                'id': holder,
                'holderId': holder,
                'holderName': 'Seller $holder',
                'itemName': 'Exercise Book',
                'requestedQuantity': 2,
                'status': 'PENDING_RECEIPT',
                'version': 0,
              },
          ],
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'seller');
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-returns')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stock hand-backs (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Awaiting another receiver'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-receive-staff-return-4')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('shop-switch-workspace')));
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-returns')))
          .onSelected!(true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stock hand-backs (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Awaiting another receiver'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-receive-staff-return-4')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('shop-staff-return-problem-5')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('shop-receive-staff-return-5')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'school manager sets multiple shop permissions on one staff record',
    (tester) async {
      final changes = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        appWith(
          {
            'currentUserId': 1,
            'currentUserName': 'Ama Manager',
            'isAdmin': true,
            'canBuy': true,
            'canConsign': true,
            'canManageRoles': true,
            'canAssignManagers': true,
            'staff': [
              {
                'id': 7,
                'name': 'Yaw Owusu',
                'username': 'yaw.owusu',
                'schoolRole': 'CLASS_TEACHER',
              },
              {'id': 8, 'name': 'Esi Boateng', 'schoolRole': 'SECRETARY'},
              {
                'id': 9,
                'name': 'School Bursar',
                'schoolRole': 'BURSAR',
                'schoolManagementAccess': true,
              },
            ],
          },
          shopRoles: const [
            {
              'id': 1,
              'userId': 8,
              'userName': 'Esi Boateng',
              'roleCode': 'SELLER',
              'active': true,
            },
          ],
          onSellerChanged: changes.add,
        ),
      );
      await tester.pumpAndSettle();
      await openWorkspace(tester, 'manager');
      expect(find.widgetWithText(ChoiceChip, 'Sellers'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Cashiers'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Office managers'), findsNothing);
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Shop staff'))
          .onSelected!(true);
      await tester.pumpAndSettle();
      final table = find.byKey(const ValueKey('shop-staff-table'));
      expect(table, findsOneWidget);
      expect(find.text('Office manager (school role)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('shop-add-staff')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shop-staff-picker-search')),
        'Yaw',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('shop-staff-picker-result-7')),
      );
      await tester.pumpAndSettle();
      final sellerMode = find.byKey(const ValueKey('shop-staff-seller-mode'));
      final cashier = find.byKey(
        const ValueKey('shop-staff-cashier-permission'),
      );
      final manager = find.byKey(
        const ValueKey('shop-staff-manager-permission'),
      );
      final save = find.byKey(const ValueKey('shop-save-staff-permissions'));
      tester.widget<DropdownButtonFormField<String>>(sellerMode).onChanged!(
        'SELLER',
      );
      tester.widget<CheckboxListTile>(cashier).onChanged!(true);
      tester.widget<CheckboxListTile>(manager).onChanged!(true);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(changes, [
        {'userId': 7, 'roleCode': 'SELLER', 'active': true},
        {'userId': 7, 'roleCode': 'CASHIER', 'active': true},
        {'userId': 7, 'roleCode': 'SHOP_MANAGER', 'active': true},
      ]);
      expect(
        tester
            .widget<DataTable>(table)
            .rows
            .where((row) => (row.key as ValueKey).value == 'shop-staff-7'),
        hasLength(1),
      );
      expect(find.text('Yaw Owusu'), findsOneWidget);
      expect(find.text('Cashier'), findsOneWidget);
      final edit = find.byKey(const ValueKey('shop-edit-permissions-7'));
      await tester.ensureVisible(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(cashier).value, isTrue);
      expect(tester.widget<CheckboxListTile>(manager).value, isTrue);
      tester.widget<DropdownButtonFormField<String>>(sellerMode).onChanged!(
        'STOCK_HOLDER',
      );
      tester.widget<CheckboxListTile>(cashier).onChanged!(false);
      await tester.pumpAndSettle();
      changes.clear();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(changes, [
        {'userId': 7, 'roleCode': 'SELLER', 'active': false},
        {'userId': 7, 'roleCode': 'CASHIER', 'active': false},
        {'userId': 7, 'roleCode': 'STOCK_HOLDER', 'active': true},
      ]);
      await tester.ensureVisible(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(cashier).value, isFalse);
      expect(tester.widget<CheckboxListTile>(manager).value, isTrue);
      tester.widget<CheckboxListTile>(cashier).onChanged!(true);
      await tester.pumpAndSettle();
      changes.clear();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(changes.single, {
        'userId': 7,
        'roleCode': 'CASHIER',
        'active': true,
      });
      final editBursar = find.byKey(const ValueKey('shop-edit-permissions-9'));
      await tester.ensureVisible(editBursar);
      await tester.pumpAndSettle();
      await tester.tap(editBursar);
      await tester.pumpAndSettle();
      final inheritedManager = tester.widget<CheckboxListTile>(manager);
      expect(inheritedManager.value, isTrue);
      expect(inheritedManager.onChanged, isNull);
      expect(find.text('Granted by the school role.'), findsOneWidget);
    },
  );

  testWidgets('manager can inspect and focus the shop on one seller', (
    tester,
  ) async {
    await tester.pumpWidget(
      appWith(
        {
          'currentUserId': 1,
          'currentUserName': 'Ama Manager',
          'isAdmin': true,
          'canBuy': true,
          'canConsign': true,
          'canSell': false,
          'canTakePayment': false,
          'canRelease': true,
          'canHoldStock': false,
          'canManageRoles': true,
          'staff': [
            {
              'id': 7,
              'name': 'Kofi Nketia',
              'username': 'kofi',
              'schoolRole': 'CLASS_TEACHER',
            },
            {
              'id': 8,
              'name': 'Adjoa Mensah',
              'username': 'adjoa',
              'schoolRole': 'SECRETARY',
            },
          ],
          'roleOptions': ['SELLER'],
          'units': ['book'],
          'categories': ['Books'],
        },
        shopRoles: const [
          {
            'id': 1,
            'userId': 7,
            'userName': 'Kofi Nketia',
            'roleCode': 'SELLER',
            'active': true,
          },
          {
            'id': 2,
            'userId': 8,
            'userName': 'Adjoa Mensah',
            'roleCode': 'SELLER',
            'active': true,
          },
        ],
        sales: const [
          {
            'id': 31,
            'createdAt': '2026-09-01T09:30:00',
            'receiptReference': 'SHOP-KOFI',
            'buyerName': 'Kofi Buyer',
            'modelType': 'CONSIGNMENT',
            'processedBy': 7,
            'processedByName': 'Kofi Nketia',
            'paymentMethod': 'CASH',
            'status': 'COLLECTED',
            'totalAmount': 8,
            'lines': [],
          },
          {
            'id': 32,
            'createdAt': '2026-09-01T10:30:00',
            'receiptReference': 'SHOP-ADJOA',
            'buyerName': 'Adjoa Buyer',
            'modelType': 'CONSIGNMENT',
            'processedBy': 8,
            'processedByName': 'Adjoa Mensah',
            'paymentMethod': 'MOMO',
            'status': 'COLLECTED',
            'totalAmount': 12,
            'lines': [],
          },
        ],
      ),
    );
    await tester.pumpAndSettle();
    await openWorkspace(tester, 'manager');

    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Shop staff'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    tester
        .widget<TextButton>(find.byKey(const ValueKey('shop-view-staff-7')))
        .onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Current stock responsibility'), findsOneWidget);
    expect(find.text('Sales and collections'), findsOneWidget);
    expect(find.text('Cash remittances and reconciliation'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shop-filter-to-seller')));
    await tester.pumpAndSettle();

    tester
        .widget<ChoiceChip>(find.byKey(const ValueKey('shop-tab-sales')))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(find.textContaining('Showing only Kofi Nketia'), findsOneWidget);
    expect(find.text('Kofi Buyer'), findsOneWidget);
    expect(find.text('Adjoa Buyer'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('shop-choose-seller-scope')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-scope-all-sellers')));
    await tester.pumpAndSettle();
    expect(find.text('Adjoa Buyer'), findsOneWidget);
  });
}
