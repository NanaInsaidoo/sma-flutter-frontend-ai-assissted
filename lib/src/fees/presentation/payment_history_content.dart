import '../../common/transaction_history.dart';

import 'package:flutter/material.dart';

import '../../common/public_id.dart';
import '../../platform/presentation/document_opener.dart';
import '../../theme/app_theme.dart';
import '../data/fee_api_client.dart';
import '../domain/fee_models.dart';

class PaymentHistoryContent extends StatefulWidget {
  const PaymentHistoryContent({
    super.key,
    required this.api,
    required this.school,
    required this.terms,
    required this.money,
  });

  final FeeApiClient api;
  final String school;
  final List<FeeAcademicTermOption> terms;
  final String Function(double amount) money;

  @override
  State<PaymentHistoryContent> createState() => _PaymentHistoryContentState();
}

class _PaymentHistoryContentState extends State<PaymentHistoryContent> {
  @override
  Widget build(BuildContext context) => TransactionHistory(
    hint: 'Student, household or receipt number',
    terms: widget.terms,
    load: (page, query, term, dates, _) => widget.api.paymentHistory(
      school: widget.school,
      page: page,
      search: query,
      term: term,
      range: dates,
    ),
    buildRow: _payment,
  );

  Widget _payment(Map<String, dynamic> row) {
    final payment = FeeStudentPayment.fromJson(row);
    final term = widget.terms.where((t) => t.id == payment.termId).firstOrNull;
    final date = payment.paymentDate;
    final student = '${row['studentName'] ?? ''}'.trim();
    final household = '${row['householdName'] ?? ''}';
    final description = '${row['description'] ?? ''}';
    final reference = displayPublicId(payment.displayReference);
    return Wrap(
      spacing: 20,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 255,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                student.isEmpty
                    ? displayPublicId(row['customStudentId'])
                    : student,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(displayPublicId(row['customStudentId'])),
              if (household.isNotEmpty) Text(household),
            ],
          ),
        ),
        SizedBox(
          width: 230,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (date != null)
                Text(MaterialLocalizations.of(context).formatMediumDate(date)),
              Text(term?.label ?? 'Term ${payment.termId}'),
              Text(reference),
              if (description.startsWith('Household split payment'))
                Text(description),
            ],
          ),
        ),
        SizedBox(
          width: 180,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.money(payment.amount),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (payment.amount != payment.netAmount)
                Text('Net ${widget.money(payment.netAmount)}'),
              Text(
                '${payment.paymentMethod} · ${payment.status.replaceAll('_', ' ')}',
              ),
              Text(
                payment.receivedBy,
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ),
        if (payment.status == 'COMPLETED' ||
            payment.status == 'PARTIALLY_REFUNDED')
          TextButton.icon(
            onPressed: () async {
              try {
                await loadAndOpenDocument(
                  () => widget.api.downloadPaymentReceipts(
                    customSchoolId: widget.school,
                    paymentIds: [payment.id],
                  ),
                  'application/pdf',
                  'Receipt-$reference.pdf',
                );
              } catch (_) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Could not open this receipt.'),
                    ),
                  );
                }
              }
            },
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('View receipt'),
          ),
      ],
    );
  }
}
