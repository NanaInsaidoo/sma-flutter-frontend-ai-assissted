import '../../fees/domain/fee_models.dart';

enum HouseholdFeeState { unavailable, notAssessed, due, settled, credit }

bool showInHousehold(String status, FeeStudentAccount? account) {
  final former = const {'ALUMNI', 'WITHDRAWN'}.contains(status.trim().toUpperCase());
  return !former || account == null || account.balance > 0;
}

bool householdHasAssessedFees(FeeStudentAccount account) {
  return account.assessments.isNotEmpty ||
      account.totalFees != 0 ||
      account.totalExpected > 0;
}

bool canReceiveHouseholdPayment(
  String studentStatus,
  FeeStudentAccount? account,
) {
  final approved = switch (studentStatus.trim().toUpperCase()) {
    'ACTIVE' ||
    'APPROVED' ||
    'INACTIVE' ||
    'ALUMNI' ||
    'SUSPENDED' ||
    'LOCKED' ||
    'WITHDRAWN' => true,
    _ => false,
  };
  return approved &&
      account != null &&
      account.balance > 0 &&
      account.assessments.any(
        (item) =>
            item.status.trim().toUpperCase() == 'ACTIVE' && item.amount > 0,
      );
}

HouseholdFeeState householdFeeState(FeeStudentAccount? account) {
  if (account == null) return HouseholdFeeState.unavailable;
  if (account.balance > 0) return HouseholdFeeState.due;
  if (account.balance < 0) return HouseholdFeeState.credit;
  if (!householdHasAssessedFees(account)) return HouseholdFeeState.notAssessed;
  return HouseholdFeeState.settled;
}

({double surcharge, double discount, double waiver}) householdFeeAdjustments(
  FeeStudentAccount account,
) {
  var surcharge = 0.0;
  var discount = 0.0;
  var waiver = 0.0;
  for (final adjustment in account.adjustments) {
    final isWaiver = adjustment.isTemplateAdjustment;
    final status = adjustment.status.trim().toUpperCase();
    final posted =
        const {'APPROVED', 'COMPLETE', 'COMPLETED'}.contains(status) ||
        (isWaiver && status == 'ACTIVE');
    if (!posted) continue;
    if (adjustment.amount > 0) {
      surcharge += adjustment.amount;
    } else if (isWaiver) {
      waiver -= adjustment.amount;
    } else {
      discount -= adjustment.amount;
    }
  }
  final net = account.totalAdjustments;
  // Older fee-account responses may only contain the net amount.
  if (((surcharge - discount - waiver - net) * 100).round() != 0) {
    return (
      surcharge: net > 0 ? net : 0,
      discount: net < 0 ? -net : 0,
      waiver: 0,
    );
  }
  return (surcharge: surcharge, discount: discount, waiver: waiver);
}

double householdOutstandingTotal(Iterable<FeeStudentAccount> accounts) {
  return accounts.fold<double>(
    0,
    (total, account) => total + (account.balance > 0 ? account.balance : 0),
  );
}

DateTime? householdNextDueDate(Iterable<FeeStudentAccount> accounts) {
  final dates =
      accounts
          .where((account) => account.balance > 0)
          .expand((account) => account.assessments)
          .where((assessment) {
            final status = assessment.status.trim().toUpperCase();
            return assessment.dueDate != null &&
                !status.contains('PAID') &&
                !status.contains('WAIVED') &&
                !status.contains('CANCELLED');
          })
          .map((assessment) => assessment.dueDate!)
          .toList()
        ..sort();
  return dates.isEmpty ? null : dates.first;
}

bool householdPaymentCountsAsReceived(FeeStudentPayment payment) {
  final status = payment.status.trim().toUpperCase();
  return payment.netAmount > 0 &&
      !status.contains('REJECTED') &&
      !status.contains('CANCELLED') &&
      !status.contains('REVERSED') &&
      !status.contains('PENDING');
}
