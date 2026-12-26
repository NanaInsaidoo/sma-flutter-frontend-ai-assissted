import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/common/public_id.dart';
import 'package:school_management_app/src/fees/domain/fee_models.dart';

void main() {
  test('all remaining families use the same presentation contract', () {
    for (final family in publicIdFamilies) {
      final canonical = '${family}8N4W6T2C9P';
      expect(displayPublicId(canonical), '$family-8N4W-6T-2C9P');
      expect(normalizePublicId(displayPublicId(canonical)), canonical);
    }
  });
  test(
    'completed payment displays its receipt without replacing payment identity',
    () {
      final payment = FeeStudentPayment.fromJson({
        'id': 1,
        'referenceNumber': 'PAY8N4W6T2C9P',
        'receiptNumber': 'RCP7K3M9R2X5A',
        'status': 'COMPLETED',
      });
      expect(payment.referenceNumber, 'PAY8N4W6T2C9P');
      expect(payment.displayReference, 'RCP7K3M9R2X5A');
      expect(displayPublicId(payment.displayReference), 'RCP-7K3M-9R-2X5A');
    },
  );
  test('pending payment has no receipt', () {
    final payment = FeeStudentPayment.fromJson({
      'id': 1,
      'referenceNumber': 'PAY8N4W6T2C9P',
      'status': 'PENDING',
    });
    expect(payment.receiptNumber, isEmpty);
    expect(payment.displayReference, 'PAY8N4W6T2C9P');
  });
  test(
    'fee adjustment exposes its public reference and retains its action key',
    () {
      final adjustment = FeeAdjustment.fromJson({
        'id': 42,
        'publicId': 'FAD8N4W6T2C9P',
      });
      expect(adjustment.id, 42);
      expect(displayPublicId(adjustment.publicId), 'FAD-8N4W-6T-2C9P');
    },
  );
}
