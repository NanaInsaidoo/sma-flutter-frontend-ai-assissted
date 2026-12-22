String? shopRefundStatusLabel(Object? status) => switch (status) {
  'REFUND_PENDING' => 'Refund pending',
  'PARTIALLY_REFUNDED' => 'Partially refunded',
  'REFUNDED' || 'FULLY_REFUNDED' => 'Fully refunded',
  _ => null,
};

String shopReturnStatusCode(Map<String, dynamic> row) =>
    '${row['refundStatus'] ?? row['status'] ?? ''}';
