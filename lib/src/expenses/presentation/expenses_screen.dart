import '../../term_review/data/headmaster_term_closure_api_client.dart';
import '../../term_review/presentation/term_sign_off_action.dart';
import '../../common/public_id.dart';
import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart' as picker;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

// ignore_for_file: unused_field, unused_element_parameter

import '../../common/approver_picker.dart';
import '../../approvals/data/approval_api_client.dart';
import '../../approvals/domain/approval_models.dart';
import '../../approvals/presentation/approvals_screen.dart';
import '../../assessments/presentation/report_pdf_download.dart';
import '../../common/display_formatters.dart';
import '../../platform/presentation/document_opener.dart';
import '../../theme/app_theme.dart';
import '../data/finance_api_client.dart';
import '../../common/transaction_history.dart';
import '../../fees/domain/fee_models.dart';
import 'expense_record_pdf.dart';
import 'finance_audit_pack_pdf.dart';
import 'finance_form_dialog.dart';
import 'finance_report_export.dart';
import 'shop_refund_register.dart';

part 'purchase_details.dart';

typedef FinancePdfDownloader =
    Future<bool> Function(String fileName, List<int> bytes);

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({
    super.key,
    required this.customSchoolId,
    this.signOffClient,
    this.accessToken,
    this.onRefreshAccessToken,
    this.recordedBy,
    this.currentUserId,
    this.role,
    this.openNewRequisitionOnLoad = false,
    this.initialRequisitionId,
    this.onNewRequisitionRequestConsumed,
    this.financeApi,
    this.approvalApi,
    this.financeCsvDownloader,
    this.financePdfDownloader,
  });

  final String customSchoolId;
  final HeadmasterTermClosureApiClient? signOffClient;
  final String? accessToken;
  final Future<String?> Function()? onRefreshAccessToken;
  final String? recordedBy;
  final int? currentUserId;
  final String? role;
  final bool openNewRequisitionOnLoad;
  final int? initialRequisitionId;
  final VoidCallback? onNewRequisitionRequestConsumed;
  final FinanceApiClient? financeApi;
  final ApprovalApiClient? approvalApi;
  final FinanceCsvDownloader? financeCsvDownloader;
  final FinancePdfDownloader? financePdfDownloader;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class RequisitionChangeNotice extends StatelessWidget {
  const RequisitionChangeNotice.discrepancy({
    super.key,
    required this.reference,
    required this.title,
    required this.onOpen,
  }) : amount = null,
       confirming = false;

  const RequisitionChangeNotice.returned({
    super.key,
    required this.reference,
    required this.title,
    required this.amount,
    required this.onOpen,
  }) : confirming = true;

  final String reference;
  final String title;
  final num? amount;
  final bool confirming;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final color = confirming
        ? const Color(0xFF855000)
        : const Color(0xFFA61B25);
    final heading = confirming ? 'Change returned' : 'Change discrepancy';
    final expected = amount == null ? '' : ' · ${_money(amount!)} expected';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: confirming ? const Color(0xFFFFF6E3) : const Color(0xFFFFF1F1),
        border: Border.all(color: color.withValues(alpha: .28)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          Text(
            '$heading · $reference$expected · $title',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color, fontWeight: FontWeight.w800),
          ),
          TextButton(
            onPressed: onOpen,
            style: TextButton.styleFrom(foregroundColor: color),
            child: Text(
              confirming ? 'Confirm change received' : 'View requisition',
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  static const _green = AppColors.green;
  static const _muted = AppColors.muted;
  static const _border = AppColors.border;
  static const _text = AppColors.text;
  late _SchoolExpenseSettings _settings;
  late _PettyCashFloat _float;
  late List<_ExpenseRecord> _expenses;
  late List<_ExpenseRecord> _refundExpenseHistory;
  late List<_RefundRecord> _refunds;
  late List<_ExpenseReversal> _expenseReversals;
  late List<_RequisitionRecord> _requisitions;
  late List<_TopUpRequest> _topUps;
  List<_FinanceActor> _topUpApprovers = [];
  List<_FinanceActor> _topUpDisbursers = [];
  late List<_PocketTransfer> _pocketTransfers;
  late List<_ReconciliationRecord> _reconciliations;
  late List<_FinancialFollowUp> _financialFollowUps;
  late final FinanceApiClient _financeApi;
  late final ApprovalApiClient _approvalApi;
  bool _isLoadingFinance = true;
  bool _isRefreshingFinance = false;
  bool _requiresCycleSetup = false;
  String? _financeLoadError;
  int? _academicTermId;
  bool _initialRequisitionHandled = false;
  Timer? _receiptReminderTimer;
  bool _isRefreshingReceiptReminders = false;

  _ExpenseTab _tab = _ExpenseTab.overview;
  _FinanceLedgerPage? _financeLedgerPage;
  _TopUpRequest? _selectedTopUp;
  List<_TopUpEvent> _selectedTopUpEvents = [];
  _ReconciliationRecord? _selectedReconciliation;
  bool _startingReconciliation = false;
  String _expenseQuery = '';
  String _expenseFilter = 'All';
  String _requisitionFilter = 'All';
  String _requisitionFundingFilter = 'All funding';
  _PettyCashSection _pettyCashSection = _PettyCashSection.workspace;
  String _topUpQuery = '';
  String _topUpFilter = 'All';
  String _transferQuery = '';
  String _reconciliationStatusFilter = 'All statuses';
  String _followUpStatusFilter = 'All statuses';
  String _followUpFundingFilter = 'All sources';
  DateTime? _reconciliationFromDate;
  DateTime? _reconciliationToDate;
  _ExpenseSortField _expenseSortField = _ExpenseSortField.date;
  bool _expenseSortAscending = false;
  int _schoolExpensePage = 0;
  int _pettyCashExpensePage = 0;
  int _myExpensePage = 0;
  int _topUpPage = 0;
  int _transferPage = 0;
  int _refundPage = 0;
  _FinanceReportType _financeReportType = _FinanceReportType.expenses;
  FeeAcademicTermOption? _reportTerm;
  Future<_ReportPeriod>? _pastReport;
  List<Map<String, dynamic>> _openingBalances = [];
  final _financeReportSearch = TextEditingController();
  String _financeReportSource = 'All sources';
  String? _financeReportCategory;
  String _financeReportStatus = 'All statuses';
  int _financeReportPage = 0;
  bool _financeReportPdfBusy = false;
  String _refundQuery = '';
  String _refundPeriodFilter = 'All dates';
  bool _isLoadingRefundRegister = false;
  int _shopRefundPendingCount = 0;
  Timer? _shopRefundTimer;
  bool _loadingShopRefundCount = false;
  String? _refundRegisterError;

  static const _expensePageSize = 8;
  static const _ledgerPageSize = 8;

  @override
  void initState() {
    super.initState();
    _settings = _SchoolExpenseSettings.empty();
    _float = _PettyCashFloat.empty();
    _expenses = [];
    _refundExpenseHistory = [];
    _refunds = [];
    _expenseReversals = [];
    _requisitions = [];
    _topUps = [];
    _pocketTransfers = [];
    _reconciliations = [];
    _financialFollowUps = [];
    _tab = _canViewAllFinance ? _ExpenseTab.overview : _ExpenseTab.requisitions;
    _financeApi =
        widget.financeApi ??
        FinanceApiClient(
          accessToken: widget.accessToken,
          onRefreshAccessToken: widget.onRefreshAccessToken,
        );
    _approvalApi =
        widget.approvalApi ??
        ApprovalApiClient(
          accessToken: widget.accessToken,
          onRefreshAccessToken: widget.onRefreshAccessToken,
        );
    unawaited(_loadFinanceWorkspace());
    if (_canViewAllFinance) {
      unawaited(_loadShopRefundCount());
      _shopRefundTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted && _tab != _ExpenseTab.shopRefunds) {
          unawaited(_loadShopRefundCount());
        }
      });
    }
  }

  @override
  void dispose() {
    _financeReportSearch.dispose();
    _receiptReminderTimer?.cancel();
    _shopRefundTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ExpensesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.role != oldWidget.role || widget.customSchoolId != oldWidget.customSchoolId) {
      _historyTerms = null;
      _reportTerm = null;
      _pastReport = null;
      _tab = _canViewAllFinance
          ? _ExpenseTab.overview
          : _ExpenseTab.requisitions;
    }
    if ((widget.openNewRequisitionOnLoad &&
            !oldWidget.openNewRequisitionOnLoad) ||
        widget.initialRequisitionId != oldWidget.initialRequisitionId) {
      _initialRequisitionHandled = false;
      _maybeOpenRequestedRequisition();
    }
  }

  double get _cashBalance => _float.cashBalance;
  double get _momoBalance => _float.momoBalance;
  double get _cashAvailable => _float.cashAvailable ?? _cashBalance;
  double get _momoAvailable => _float.momoAvailable ?? _momoBalance;
  double get _totalFloatBalance => _cashBalance + _momoBalance;
  bool get _canApproveFinance {
    final role = widget.role?.trim().toUpperCase();
    return role == 'ADMINISTRATOR' ||
        role == 'ADMIN' ||
        role == 'HEADMASTER' ||
        role == 'HEAD_TEACHER' ||
        role == 'SUPER_ADMIN';
  }

  bool get _canViewAllFinance {
    final role = widget.role?.trim().toUpperCase();
    return role == 'ADMINISTRATOR' ||
        role == 'ADMIN' ||
        role == 'HEADMASTER' ||
        role == 'HEAD_TEACHER' ||
        role == 'BURSAR' ||
        role == 'SUPER_ADMIN';
  }

  List<_ExpenseTab> get _visibleTabs => _canViewAllFinance
      ? _ExpenseTab.values
            .where((tab) => tab != _ExpenseTab.myExpenses)
            .toList()
      : const [_ExpenseTab.requisitions, _ExpenseTab.myExpenses];

  List<_ExpenseRecord> get _recentExpenses {
    final records = List<_ExpenseRecord>.from(_expenses)
      ..sort((left, right) {
        final dateOrder = right.transactionDate.compareTo(left.transactionDate);
        if (dateOrder != 0) return dateOrder;
        return (right.serverId ?? 0).compareTo(left.serverId ?? 0);
      });
    return records.take(5).toList();
  }

  double _netSpend(Iterable<_ExpenseRecord> records) =>
      records.fold<int>(
        0,
        (cents, item) => cents + (item.accountingAmount * 100).round(),
      ) /
      100;

  bool _isCurrentUser(int? userId) =>
      userId != null && widget.currentUserId == userId;

  bool _isAssignedRequisitionApprover(_RequisitionRecord item) =>
      _isCurrentUser(item.approverUserId);

  bool _canReviewRequisition(_RequisitionRecord item) =>
      _canApproveFinance &&
      _isAssignedRequisitionApprover(item) &&
      !_isCurrentUser(item.requesterUserId) &&
      item.status == _RequisitionStatus.pending &&
      !item.isEmergency &&
      item.shopRefundId == null;

  _AdvanceAction? _advanceTask(_RequisitionRecord item) =>
      switch (item.status) {
        _RequisitionStatus.awaitingRelease
            when item.isSchoolFundsAdvance &&
                _isCurrentUser(item.advanceDisburserId) =>
          _AdvanceAction.release,
        _RequisitionStatus.awaitingReceipt
            when item.isSchoolFundsAdvance &&
                _isCurrentUser(item.requesterUserId) =>
          _AdvanceAction.receive,
        _RequisitionStatus.disputed
            when _isCurrentUser(item.advanceDisburserId) =>
          _AdvanceAction.correct,
        _RequisitionStatus.changeDue || _RequisitionStatus.changeDisputed
            when _isCurrentUser(item.requesterUserId) =>
          _AdvanceAction.reportChange,
        _RequisitionStatus.awaitingChangeConfirmation
            when _isCurrentUser(item.advanceDisburserId) =>
          _AdvanceAction.confirmChange,
        _ => null,
      };

  int get _pendingRequisitionCount => _requisitions
      .where(
        (item) =>
            item.shopRefundId == null &&
            item.status == _RequisitionStatus.pending,
      )
      .length;

  int get _pendingApprovalCount {
    final requisitions = _requisitions.where(
      (item) =>
          item.status == _RequisitionStatus.pending &&
          _isAssignedRequisitionApprover(item),
    );
    final topUpApprovals = _topUps.where(
      (item) =>
          item.status == _TopUpStatus.pending &&
          _isCurrentUser(item.approverUserId),
    );
    final disbursements = _topUps.where(
      (item) =>
          (item.status == _TopUpStatus.approved ||
              item.status == _TopUpStatus.disputed) &&
          _isCurrentUser(item.disburserUserId),
    );
    final confirmations = _topUps.where(
      (item) =>
          (item.status == _TopUpStatus.disbursed ||
              item.status == _TopUpStatus.corrected) &&
          _isCurrentUser(item.requesterUserId),
    );
    final financeReviews = _canApproveFinance
        ? _expenses.where(
            (item) =>
                item.status == _ExpenseStatus.pendingRatification ||
                item.varianceStatus == _VarianceStatus.pendingReview,
          )
        : const <_ExpenseRecord>[];
    final reversalApprovals = _expenseReversals.where(
      (item) =>
          item.status == _ExpenseReversalStatus.pending &&
          _isCurrentUser(item.approverUserId),
    );
    return requisitions.length +
        _requisitions.where((item) => _advanceTask(item) != null).length +
        topUpApprovals.length +
        disbursements.length +
        confirmations.length +
        financeReviews.length +
        reversalApprovals.length;
  }

  int get _activeTopUpCount =>
      _topUps.where((item) => !item.status.isHistorical).length;

  int get _openReconciliationCount => _reconciliations
      .where(
        (item) =>
            item.status == _ReconciliationStatus.requested ||
            item.status == _ReconciliationStatus.inProgress ||
            item.status == _ReconciliationStatus.awaitingReview ||
            item.status == _ReconciliationStatus.varianceOpen,
      )
      .length;

  int get _openFollowUpCount =>
      _financialFollowUps.where((item) => !item.isClosed).length;

  int get _pettyCashPendingCount =>
      _activeTopUpCount + _openReconciliationCount;

  String _pendingItemLabel(int count, String singular, String plural) =>
      '$count ${count == 1 ? singular : plural} pending';

  String get _pettyCashBadgeMessage {
    final parts = <String>[
      if (_activeTopUpCount > 0)
        _pendingItemLabel(
          _activeTopUpCount,
          'top-up request',
          'top-up requests',
        ),
      if (_openReconciliationCount > 0)
        _pendingItemLabel(
          _openReconciliationCount,
          'reconciliation',
          'reconciliations',
        ),
    ];
    return parts.join(', ');
  }

  List<_TopUpRequest> get _overdueFundsConfirmations {
    final now = DateTime.now();
    final records = _topUps.where((item) {
      final disbursedAt = item.disbursedAt;
      final awaitingConfirmation =
          item.status == _TopUpStatus.disbursed ||
          item.status == _TopUpStatus.disputed ||
          item.status == _TopUpStatus.corrected;
      return awaitingConfirmation &&
          disbursedAt != null &&
          now.difference(disbursedAt).inMinutes >= 15;
    }).toList();
    records.sort(
      (left, right) => left.disbursedAt!.compareTo(right.disbursedAt!),
    );
    return records;
  }

  int _confirmationLateByMinutes(_TopUpRequest item) =>
      (DateTime.now().difference(item.disbursedAt!).inMinutes - 15).clamp(
        0,
        999999,
      );

  void _syncReceiptReminderTimer() {
    final hasAwaitingConfirmation = _topUps.any(
      (item) =>
          item.disbursedAt != null &&
          (item.status == _TopUpStatus.disbursed ||
              item.status == _TopUpStatus.disputed ||
              item.status == _TopUpStatus.corrected),
    );
    if (!hasAwaitingConfirmation) {
      _receiptReminderTimer?.cancel();
      _receiptReminderTimer = null;
      return;
    }
    _receiptReminderTimer ??= Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(() {});
      unawaited(_refreshTopUpsForReminders());
    });
  }

  Future<void> _refreshTopUpsForReminders() async {
    final termId = _academicTermId;
    if (!_canViewAllFinance ||
        termId == null ||
        _isRefreshingReceiptReminders) {
      return;
    }
    _isRefreshingReceiptReminders = true;
    try {
      final response = await _financeApi.get(
        '/api/schools/${widget.customSchoolId}/finance/top-ups',
        query: {'academicTermId': '$termId', 'page': '0', 'size': '200'},
      );
      if (!mounted) return;
      setState(() => _topUps = _topUpRecords(response));
      _syncReceiptReminderTimer();
    } on FinanceApiException {
      // Keep the current reminder visible and retry on the next minute tick.
    } finally {
      _isRefreshingReceiptReminders = false;
    }
  }

  List<_ExpenseRecord> _visibleExpensesFor(_ExpenseSource? source) {
    final query = _expenseQuery.trim().toLowerCase();
    final records = _expenses.where((item) {
      final matchesQuery =
          query.isEmpty ||
          publicIdMatches(item.expenseId, query) ||
          item.description.toLowerCase().contains(query) ||
          item.payee.toLowerCase().contains(query) ||
          item.category.toLowerCase().contains(query) ||
          item.purchase.items.any(
            (line) =>
                line.name.toLowerCase().contains(query) ||
                line.category.toLowerCase().contains(query),
          ) ||
          item.purchase.receipts.any(
            (line) => line.receiptLabel.toLowerCase().contains(query),
          ) ||
          (source == _ExpenseSource.direct &&
              (item.receiptNumber.toLowerCase().contains(query) ||
                  item.refunds.any(
                    (refund) =>
                        refund.refundId.toLowerCase().contains(query) ||
                        refund.reference.toLowerCase().contains(query),
                  ) ||
                  item.reversals.any(
                    (reversal) =>
                        reversal.reference.toLowerCase().contains(query),
                  )));
      final matchesFilter =
          _expenseFilter == 'All' ||
          (_expenseFilter == 'Emergency' && item.isEmergency) ||
          (_expenseFilter == 'Refunded' &&
              (item.status == _ExpenseStatus.partiallyRefunded ||
                  item.status == _ExpenseStatus.fullyRefunded));
      return (source == null || item.source == source) &&
          matchesQuery &&
          matchesFilter;
    }).toList();
    records.sort((left, right) {
      final comparison = switch (_expenseSortField) {
        _ExpenseSortField.expense => left.description.toLowerCase().compareTo(
          right.description.toLowerCase(),
        ),
        _ExpenseSortField.amount => left.accountingAmount.compareTo(
          right.accountingAmount,
        ),
        _ExpenseSortField.status => left.status.label.compareTo(
          right.status.label,
        ),
        _ExpenseSortField.date => left.transactionDate.compareTo(
          right.transactionDate,
        ),
      };
      if (comparison != 0) {
        return _expenseSortAscending ? comparison : -comparison;
      }
      final idComparison = (left.serverId ?? 0).compareTo(right.serverId ?? 0);
      return _expenseSortAscending ? idComparison : -idComparison;
    });
    return records;
  }

  int _expensePageFor(_ExpenseSource? source) => switch (source) {
    _ExpenseSource.direct => _schoolExpensePage,
    _ExpenseSource.pettyCash => _pettyCashExpensePage,
    null => _myExpensePage,
  };

  void _setExpensePage(_ExpenseSource? source, int page) {
    setState(() {
      if (source == _ExpenseSource.direct) {
        _schoolExpensePage = page;
      } else if (source == _ExpenseSource.pettyCash) {
        _pettyCashExpensePage = page;
      } else {
        _myExpensePage = page;
      }
    });
  }

  void _resetExpensePages() {
    _schoolExpensePage = 0;
    _pettyCashExpensePage = 0;
    _myExpensePage = 0;
  }

  void _sortExpenses(_ExpenseSortField field) {
    setState(() {
      if (_expenseSortField == field) {
        _expenseSortAscending = !_expenseSortAscending;
      } else {
        _expenseSortField = field;
        _expenseSortAscending = field != _ExpenseSortField.date;
      }
      _resetExpensePages();
    });
  }

  List<_RequisitionRecord> get _visibleRequisitions {
    return _requisitions.where((item) {
      final matchesStatus =
          _requisitionFilter == 'All' ||
          item.status.label == _requisitionFilter;
      final matchesFunding =
          _requisitionFundingFilter == 'All funding' ||
          (!item.fundingUnselected &&
              item.fundingSource.label == _requisitionFundingFilter);
      return matchesStatus && matchesFunding;
    }).toList();
  }

  List<_TopUpRequest> get _visibleTopUps {
    final query = _topUpQuery.trim().toLowerCase();
    return _topUps.where((item) {
      final matchesQuery =
          query.isEmpty || publicIdMatches(item.requestId, query);
      final matchesStatus =
          _topUpFilter == 'All' || item.status.label == _topUpFilter;
      return matchesQuery && matchesStatus;
    }).toList();
  }

  List<_PocketTransfer> get _visibleTransfers {
    final query = _transferQuery.trim().toLowerCase();
    return _pocketTransfers.where((item) {
      return query.isEmpty ||
          publicIdMatches(item.id, query) ||
          item.fromPocket.toLowerCase().contains(query) ||
          item.toPocket.toLowerCase().contains(query) ||
          publicIdMatches(item.reference, query);
    }).toList();
  }

  List<_ReconciliationRecord> get _visibleReconciliations {
    final records = _reconciliations.where((item) {
      final matchesStatus =
          _reconciliationStatusFilter == 'All statuses' ||
          item.statusLabel == _reconciliationStatusFilter;
      final matchesFrom =
          _reconciliationFromDate == null ||
          !item.requestedAt.isBefore(_startOfDay(_reconciliationFromDate!));
      final matchesTo =
          _reconciliationToDate == null ||
          !item.requestedAt.isAfter(_endOfDay(_reconciliationToDate!));
      return matchesStatus && matchesFrom && matchesTo;
    }).toList()..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
    return records;
  }

  List<_RefundRecord> get _visibleRefunds {
    final query = _refundQuery.trim().toLowerCase();
    final now = DateTime.now();
    final records = _refunds.where((item) {
      final matchesQuery =
          query.isEmpty ||
          publicIdMatches(item.refundId, query) ||
          publicIdMatches(item.originalExpenseId, query) ||
          item.originalDescription.toLowerCase().contains(query) ||
          item.payee.toLowerCase().contains(query) ||
          publicIdMatches(item.reference, query);
      final matchesPeriod = switch (_refundPeriodFilter) {
        'This month' =>
          item.receivedDate.year == now.year &&
              item.receivedDate.month == now.month,
        'This term' => item.academicTermId == _academicTermId,
        _ => true,
      };
      return matchesQuery && matchesPeriod;
    }).toList()..sort((a, b) => b.receivedDate.compareTo(a.receivedDate));
    return records;
  }

  double _refundTotal(Iterable<_RefundRecord> records) =>
      records.fold(0, (total, item) => total + item.amount);

  List<_FinancialFollowUp> get _expectedRefundFollowUps => _financialFollowUps
      .where(
        (item) => item.type == _FollowUpType.vendorRefund && !item.isClosed,
      )
      .toList();

  double get _expectedRefundAmount =>
      _expectedRefundFollowUps.fold(0, (total, item) => total + item.amount);

  bool _isAssignedCount(_ReconciliationRecord record) =>
      record.status == _ReconciliationStatus.requested &&
      _isCurrentUser(record.assignedToUserId);

  bool _isAssignedReview(_ReconciliationRecord record) =>
      record.status == _ReconciliationStatus.awaitingReview &&
      _isCurrentUser(record.requestedByUserId) &&
      !_isCurrentUser(record.assignedToUserId);

  _ReconciliationRecord? get _activeReconciliation {
    for (final record in _reconciliations) {
      if (record.status == _ReconciliationStatus.inProgress) {
        return record;
      }
    }
    return null;
  }

  Future<void> _refreshFinancePage() async {
    if (_isRefreshingFinance || _isLoadingFinance || _isLoadingRefundRegister) {
      return;
    }
    setState(() => _isRefreshingFinance = true);
    try {
      if (_financeLedgerPage == _FinanceLedgerPage.refunds) {
        await _loadRefundRegister();
      } else {
        await Future.wait([
          _reloadFinanceRecords(),
          if (_canViewAllFinance) _loadShopRefundCount(),
        ]);
      }
    } finally {
      if (mounted) setState(() => _isRefreshingFinance = false);
    }
  }

  Future<void> _reloadFinanceRecords() async {
    await _loadFinanceWorkspace(showLoading: false);
    final selectedTopUp = _selectedTopUp;
    if (mounted && selectedTopUp != null) {
      await _loadTopUpEvents(selectedTopUp);
    }
  }

  Future<void> _loadFinanceWorkspace({bool showLoading = true}) async {
    int? resolvedTermId;
    if (showLoading && mounted) {
      setState(() {
        _isLoadingFinance = true;
        _financeLoadError = null;
      });
    }

    try {
      final context = _asMap(
        await _financeApi.get(
          '/api/schools/${widget.customSchoolId}/academic-context/current',
        ),
      );
      final termId = _termIdFromContext(context);
      if (termId == null) {
        throw const FinanceApiException(
          'No current academic term is configured for this school.',
        );
      }
      resolvedTermId = termId;

      final termQuery = <String, String>{
        'academicTermId': '$termId',
        'page': '0',
        'size': '200',
      };
      final results = await Future.wait<dynamic>([
        _financeApi.get(
          '/api/schools/${widget.customSchoolId}/finance/${_canViewAllFinance ? 'overview' : 'policy'}',
          query: {'academicTermId': '$termId'},
        ),
        _loadFinancePages('requisitions', {'academicTermId': '$termId'}),
        _financeApi.get(
          '/api/schools/${widget.customSchoolId}/finance/top-up-actors',
        ),
        if (_canViewAllFinance) ...[
          _loadFinanceTransactions(termId: termId),
          _financeApi.get(
            '/api/schools/${widget.customSchoolId}/finance/reconciliations',
            query: termQuery,
          ),
          _financeApi.get(
            '/api/schools/${widget.customSchoolId}/finance/follow-ups',
            query: termQuery,
          ),
          _financeApi.get(
            '/api/schools/${widget.customSchoolId}/finance/top-ups',
            query: termQuery,
          ),
        ] else
          _financeApi.get(
            '/api/schools/${widget.customSchoolId}/finance/transactions/mine',
            query: termQuery,
          ),
      ]);

      if (!mounted) return;
      final overview = _asMap(results[0]);
      final cycle = _canViewAllFinance ? _asMap(overview['cycle']) : overview;
      final pockets = _asMap(overview['pockets']);
      final available = _asMap(overview['availablePockets']);
      final reserved = _asMap(overview['reservedPockets']);
      final transactions = _parseExpenseTransactions(results[3]);
      final topUps = _canViewAllFinance
          ? _topUpRecords(results[6])
          : <_TopUpRequest>[];
      final actors = _asMap(results[2]);
      final reconciliations = _canViewAllFinance
          ? _reconciliationRecords(results[4])
          : <_ReconciliationRecord>[];
      final selectedTopUpId = _selectedTopUp?.serverId;
      final selectedReconciliationId = _selectedReconciliation?.serverId;
      _TopUpRequest? refreshedTopUp;
      _ReconciliationRecord? refreshedReconciliation;
      if (selectedTopUpId != null) {
        for (final item in topUps) {
          if (item.serverId == selectedTopUpId) {
            refreshedTopUp = item;
            break;
          }
        }
      }
      if (selectedReconciliationId != null) {
        for (final item in reconciliations) {
          if (item.serverId == selectedReconciliationId) {
            refreshedReconciliation = item;
            break;
          }
        }
      }
      setState(() {
        _academicTermId = termId;
        _openingBalances = transactions.openingBalances;
        _settings = _settingsFromCycle(cycle);
        _float = _PettyCashFloat(
          cashBalance: _asDouble(pockets['cash'] ?? cycle['cashBalance']),
          momoBalance: _asDouble(pockets['momo'] ?? cycle['momoBalance']),
          cashAvailable: _nullableDouble(available['cash']),
          momoAvailable: _nullableDouble(available['momo']),
          cashReserved: _nullableDouble(reserved['cash']),
          momoReserved: _nullableDouble(reserved['momo']),
          status: _floatStatus(cycle['status']),
        );
        _requisitions = _requisitionRecords(results[1]);
        _expenses = transactions.expenses;
        _expenseReversals = transactions.reversals;
        if (_canViewAllFinance) {
          _refundExpenseHistory = transactions.expenses;
          _refunds = transactions.refunds
              .where(
                (refund) =>
                    refund.academicTermId == null ||
                    refund.academicTermId == termId,
              )
              .toList();
        }
        _pocketTransfers = _canViewAllFinance
            ? _transferRecords(results[3])
            : <_PocketTransfer>[];
        _topUps = topUps;
        _topUpApprovers = _financeActors(actors['approvers']);
        _topUpDisbursers = _financeActors(actors['disbursers']);
        _reconciliations = reconciliations;
        if (selectedTopUpId != null) {
          _selectedTopUp = refreshedTopUp;
        }
        if (selectedReconciliationId != null) {
          _selectedReconciliation = refreshedReconciliation;
        }
        _financialFollowUps = _canViewAllFinance
            ? _followUpRecords(results[5])
            : <_FinancialFollowUp>[];
        _isLoadingFinance = false;
        _requiresCycleSetup = false;
        _financeLoadError = null;
      });
      _syncReceiptReminderTimer();
    } on FinanceApiException catch (error) {
      if (!mounted) return;
      final requiresCycleSetup = error.message.toLowerCase().contains(
        'set up the petty-cash cycle',
      );
      if (_isRefreshingFinance && !requiresCycleSetup) {
        _snack(error.message);
        return;
      }
      setState(() {
        _isLoadingFinance = false;
        _academicTermId = resolvedTermId ?? _academicTermId;
        _requiresCycleSetup = requiresCycleSetup;
        _financeLoadError = requiresCycleSetup ? null : error.message;
      });
    } catch (_) {
      if (!mounted) return;
      const message =
          'Unable to load expenses and petty cash data from the server.';
      if (_isRefreshingFinance) {
        _snack(message);
        return;
      }
      setState(() {
        _isLoadingFinance = false;
        _financeLoadError = message;
      });
    }
    _maybeOpenRequestedRequisition();
  }

  void _maybeOpenRequestedRequisition() {
    if (!mounted ||
        (!widget.openNewRequisitionOnLoad &&
            widget.initialRequisitionId == null) ||
        _initialRequisitionHandled ||
        _isLoadingFinance ||
        _financeLoadError != null ||
        _requiresCycleSetup ||
        _academicTermId == null) {
      return;
    }
    _initialRequisitionHandled = true;
    final id = widget.initialRequisitionId;
    if (id == null) widget.onNewRequisitionRequestConsumed?.call();
    setState(() => _tab = _ExpenseTab.requisitions);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (id == null) {
        _openCreateRequisitionDialog();
      } else {
        _openExistingRequisition(id);
      }
    });
  }

  Future<void> _openExistingRequisition(int id) async {
    var item = _requisitions
        .where((record) => record.serverId == id)
        .firstOrNull;
    if (item == null) {
      try {
        final response = await _financeApi.get(
          '/api/schools/${widget.customSchoolId}/finance/requisitions/$id',
        );
        item = _requisitionRecords([response]).firstOrNull;
      } on FinanceApiException catch (error) {
        if (mounted) _snack(error.message);
        return;
      }
    }
    if (!mounted || widget.initialRequisitionId != id) return;
    if (item == null ||
        item.serverId != id ||
        (!_isCurrentUser(item.requesterUserId) &&
            !_canReviewRequisition(item) &&
            _advanceTask(item) != _AdvanceAction.confirmChange)) {
      _snack(
        'This requisition is unavailable. Refresh your requests and try again.',
      );
      return;
    }
    if (_advanceTask(item) == _AdvanceAction.confirmChange) {
      await _openChangeDialog(item, _AdvanceAction.confirmChange);
    } else {
      _openRequisitionWorkspace(item);
    }
  }

  Widget _buildCycleSetupState() {
    final canSetUpCycle = _canApproveFinance;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 46,
                    color: AppColors.green,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    canSetUpCycle
                        ? 'Set up petty cash for this term'
                        : 'Petty cash setup is pending',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.text,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    canSetUpCycle
                        ? 'This academic term does not yet have a petty-cash cycle. '
                              'Configure the float controls before recording expenses, '
                              'transfers, top-ups, or reconciliations.'
                        : 'An administrator or head teacher must configure the term’s '
                              'float controls before the bursar can record expenses, '
                              'transfers, top-ups, or reconciliations.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted, height: 1.45),
                  ),
                  const SizedBox(height: 22),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (canSetUpCycle) ...[
                        OutlinedButton.icon(
                          onPressed: _openPettyCashSetupHelp,
                          icon: const Icon(Icons.help_outline_rounded),
                          label: const Text('Setup help'),
                        ),
                        FilledButton.icon(
                          onPressed: _openCycleSetupDialog,
                          icon: const Icon(Icons.settings_outlined),
                          label: const Text('Set up cycle'),
                        ),
                      ],
                      _refreshFinanceButton(),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openPettyCashSetupHelp() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.help_outline_rounded, color: AppColors.green),
            SizedBox(width: 10),
            Text('Petty-cash setup help'),
          ],
        ),
        content: SizedBox(
          width: 680,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'These settings control how much the school keeps as petty cash and when replenishment is recommended.',
                  style: TextStyle(color: AppColors.muted, height: 1.45),
                ),
                const SizedBox(height: 18),
                _setupHelpItem(
                  title: 'Approved float',
                  description:
                      'The total petty-cash amount authorised for the term. Cash and MoMo together should normally not exceed this amount.',
                  example: 'Example: GH¢1,000',
                ),
                _setupHelpItem(
                  title: 'Single petty-cash expense limit',
                  description:
                      'The maximum allowed for one petty-cash transaction. Larger payments should use another payment route or receive additional authorisation.',
                  example: 'Example: GH¢300',
                ),
                _setupHelpItem(
                  title: 'Refill threshold',
                  description:
                      'The remaining Cash and MoMo balance at which the system warns that petty cash is running low. It recommends a top-up but does not add money automatically.',
                  example: 'Example: GH¢250',
                ),
                _setupHelpItem(
                  title: 'Variance tolerance',
                  description:
                      'The percentage used to classify the difference between the approved amount and actual spending. Every difference remains visible and must be reviewed.',
                  example:
                      'Example: approved GH¢200, actual GH¢205 = 2.5% variance',
                ),
                _setupHelpItem(
                  title: 'Requisition expiry',
                  description:
                      'How long a submitted requisition remains valid. Once it expires, it can no longer be approved or used to record spending.',
                  example: 'Recommended: 7 days',
                ),
                _setupHelpItem(
                  title: 'Automatic approval',
                  description:
                      'Standard petty-cash requests need manual approval unless automatic approval is enabled and the amount is within the limit. Both kinds of approval reserve funds in the selected pocket.',
                  example: 'Recommended: Off until the school adopts a policy',
                ),
                _setupHelpItem(
                  title: 'MoMo wallet number',
                  description:
                      'The school wallet used for the MoMo portion of petty cash. Leave it empty when the school operates with cash only.',
                  example: 'Optional',
                ),
                _setupHelpItem(
                  title: 'Capture transaction fees',
                  description:
                      'Records MoMo and bank charges separately so the true cost and pocket balance remain accurate.',
                  example: 'Recommended: On',
                ),
                _setupHelpItem(
                  title: 'Allow self-disbursement',
                  description:
                      'Allows an approved requester to release the funds themselves. Leave this off when a separate bursar or custodian controls payments.',
                  example: 'Recommended: Off',
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.green.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.green.withValues(alpha: .25),
                    ),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Recommended starting configuration',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Approved float: GH¢1,000\n'
                        'Single petty-cash expense limit: GH¢300\n'
                        'Refill threshold: GH¢250\n'
                        'Variance tolerance: 5%\n'
                        'Requisition expiry: 7 days',
                        style: TextStyle(height: 1.55),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'After saving the cycle, record the initial funding through the first top-up so the Cash and MoMo pocket balances have a complete audit trail.',
                  style: TextStyle(color: AppColors.muted, height: 1.45),
                ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  void _openCycleSettingsHistory() {
    final cycleId = _settings.cycleId;
    if (cycleId == null) {
      _snack('Save the petty-cash settings before viewing their history.');
      return;
    }
    final history = _financeApi.get(
      '/api/schools/${widget.customSchoolId}/finance/notes',
      query: {'parentType': 'CYCLE', 'parentId': '$cycleId'},
    );
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Petty-cash settings history'),
        content: SizedBox(
          width: 640,
          child: FutureBuilder<dynamic>(
            future: history,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 160,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return const _InlineNotice(
                  icon: Icons.sync_problem_outlined,
                  color: AppColors.amber,
                  text: 'Settings history could not be loaded.',
                );
              }
              final entries = _financeHistoryEntries(snapshot.data);
              if (entries.isEmpty) {
                return const Text(
                  'No settings changes have been recorded yet.',
                  style: TextStyle(color: AppColors.muted),
                );
              }
              return SingleChildScrollView(
                child: Column(
                  children: [
                    for (final entry in entries)
                      _ActionTile(
                        icon: entry.icon,
                        iconColor: entry.color,
                        title: entry.label,
                        subtitle:
                            '${entry.author} · ${_dateTime(entry.createdAt)}${entry.note.isEmpty ? '' : '\n${entry.note}'}',
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _setupHelpItem({
    required String title,
    required String description,
    required String example,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(description, style: const TextStyle(height: 1.4)),
          const SizedBox(height: 4),
          Text(
            example,
            style: const TextStyle(
              color: AppColors.green,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openCycleSetupDialog() async {
    final isExistingCycle = _settings.cycleId != null;
    final approvedController = TextEditingController(
      text: _amountInput(_settings.floatApprovedAmount),
    );
    final ceilingController = TextEditingController(
      text: _amountInput(_settings.floatCeiling),
    );
    final thresholdController = TextEditingController(
      text: _amountInput(_settings.floatThreshold),
    );
    final momoController = TextEditingController(
      text: _settings.momoWalletNumber,
    );
    final toleranceController = TextEditingController(
      text: isExistingCycle
          ? _formatPercentage(_settings.varianceTolerancePercent)
          : '5',
    );
    final expiryController = TextEditingController(
      text: isExistingCycle ? '${_settings.requisitionExpiryDays}' : '7',
    );
    final autoApprovalController = TextEditingController(
      text: _amountInput(_settings.autoApprovalLimit),
    );
    var captureTransactionFees = isExistingCycle
        ? _settings.captureTransactionFees
        : true;
    var selfDisburse = _settings.selfDisburse;
    var autoApprovePettyCash = _settings.autoApprovePettyCash;
    var isSaving = false;
    String? errorMessage;
    final formKey = GlobalKey<FormState>();

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: !isSaving,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    isExistingCycle
                        ? 'Petty-cash settings'
                        : 'Set up petty-cash cycle',
                  ),
                ),
                if (isExistingCycle)
                  TextButton.icon(
                    onPressed: _openCycleSettingsHistory,
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: const Text('History'),
                  ),
                TextButton.icon(
                  onPressed: _openPettyCashSetupHelp,
                  icon: const Icon(Icons.help_outline_rounded, size: 18),
                  label: const Text('Help'),
                ),
              ],
            ),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'These controls apply only to the current academic term.',
                        style: TextStyle(color: AppColors.muted),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: _cycleAmountField(
                              controller: approvedController,
                              label: 'Approved float (GH¢)',
                              hint: 'e.g. 1000',
                              validator: (text) {
                                final value = _strictAmount(text ?? '');
                                return value == null || value <= 0
                                    ? 'Enter an amount greater than zero.'
                                    : null;
                              },
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: _cycleAmountField(
                              controller: ceilingController,
                              label: 'Single petty-cash expense limit (GH¢)',
                              hint: 'e.g. 300',
                              validator: (text) {
                                final value = _strictAmount(text ?? '');
                                final approved = _strictAmount(
                                  approvedController.text,
                                );
                                if (value == null || value <= 0) {
                                  return 'Enter an amount greater than zero.';
                                }
                                return approved != null && value > approved
                                    ? 'Cannot exceed the approved float.'
                                    : null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _cycleAmountField(
                              controller: thresholdController,
                              label: 'Refill threshold (GH¢)',
                              hint: 'e.g. 250',
                              validator: (text) {
                                final value = _strictAmount(text ?? '');
                                final approved = _strictAmount(
                                  approvedController.text,
                                );
                                if (value == null || value < 0) {
                                  return 'Enter zero or a valid amount.';
                                }
                                return approved != null && value > approved
                                    ? 'Cannot exceed the approved float.'
                                    : null;
                              },
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: _cycleAmountField(
                              controller: toleranceController,
                              label: 'Variance tolerance (%)',
                              hint: 'e.g. 5',
                              validator: (text) {
                                final value = _strictAmount(text ?? '');
                                return value == null || value < 0 || value > 100
                                    ? 'Enter a percentage from 0 to 100.'
                                    : null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _cycleTextField(
                        controller: momoController,
                        label: 'MoMo wallet number (optional)',
                        hint: 'e.g. 024 000 0000',
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 14),
                      _cycleTextField(
                        controller: expiryController,
                        label: 'Requisition expiry (days)',
                        hint: 'e.g. 7',
                        keyboardType: TextInputType.number,
                        validator: (text) {
                          final value = int.tryParse(text?.trim() ?? '');
                          return value == null || value < 1 || value > 90
                              ? 'Enter a validity period from 1 to 90 days.'
                              : null;
                        },
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Automatically approve small requests',
                        ),
                        subtitle: const Text(
                          'Standard requests within the limit are approved automatically when the selected pocket has enough available to reserve.',
                        ),
                        value: autoApprovePettyCash,
                        onChanged: isSaving
                            ? null
                            : (value) => setDialogState(
                                () => autoApprovePettyCash = value,
                              ),
                      ),
                      if (autoApprovePettyCash) ...[
                        const SizedBox(height: 6),
                        _cycleAmountField(
                          controller: autoApprovalController,
                          label: 'Automatic approval limit (GH¢)',
                          hint: 'e.g. 100',
                          validator: (text) {
                            final value = _strictAmount(text ?? '');
                            final ceiling = _strictAmount(
                              ceilingController.text,
                            );
                            if (value == null || value <= 0) {
                              return 'Enter an amount greater than zero.';
                            }
                            return ceiling != null && value > ceiling
                                ? 'Cannot exceed the single expense limit.'
                                : null;
                          },
                        ),
                        const SizedBox(height: 8),
                      ],
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Capture transaction fees'),
                        subtitle: const Text(
                          'Record MoMo and bank charges separately from expenses.',
                        ),
                        value: captureTransactionFees,
                        onChanged: isSaving
                            ? null
                            : (value) => setDialogState(
                                () => captureTransactionFees = value,
                              ),
                      ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Allow self-disbursement'),
                        subtitle: const Text(
                          'Permit an approved requester to disburse funds.',
                        ),
                        value: selfDisburse,
                        onChanged: isSaving
                            ? null
                            : (value) =>
                                  setDialogState(() => selfDisburse = value),
                      ),
                      if (errorMessage != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          errorMessage!,
                          style: const TextStyle(color: AppColors.red),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        if (!(formKey.currentState?.validate() ?? false)) {
                          return;
                        }
                        final approved = _strictAmount(
                          approvedController.text,
                        )!;
                        final ceiling = _strictAmount(ceilingController.text)!;
                        final threshold = _strictAmount(
                          thresholdController.text,
                        )!;
                        final tolerance = _strictAmount(
                          toleranceController.text,
                        )!;
                        final expiry = int.parse(expiryController.text.trim());
                        final autoApprovalLimit = autoApprovePettyCash
                            ? _strictAmount(autoApprovalController.text)!
                            : 0.0;
                        setDialogState(() {
                          isSaving = true;
                          errorMessage = null;
                        });
                        try {
                          await _financeApi.put(
                            '/api/schools/${widget.customSchoolId}/finance/cycles/${_academicTermId!}',
                            body: {
                              'floatApprovedAmount': approved,
                              'floatCeiling': ceiling,
                              'floatThreshold': threshold,
                              'momoWalletNumber': momoController.text.trim(),
                              'captureTransactionFees': captureTransactionFees,
                              'selfDisburse': selfDisburse,
                              'varianceTolerancePercent': tolerance,
                              'requisitionExpiryDays': expiry,
                              'autoApprovePettyCash': autoApprovePettyCash,
                              'autoApprovalLimit': autoApprovalLimit,
                            },
                          );
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                          if (!mounted) return;
                          await _loadFinanceWorkspace();
                          if (mounted) {
                            _snack(
                              isExistingCycle
                                  ? 'Petty-cash settings updated.'
                                  : 'Petty-cash cycle set up for this term.',
                            );
                          }
                        } on FinanceApiException catch (error) {
                          if (dialogContext.mounted) {
                            setDialogState(() {
                              isSaving = false;
                              errorMessage = error.message;
                            });
                          }
                        } catch (_) {
                          if (dialogContext.mounted) {
                            setDialogState(() {
                              isSaving = false;
                              errorMessage =
                                  'The petty-cash cycle could not be saved.';
                            });
                          }
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(isExistingCycle ? 'Save settings' : 'Save cycle'),
              ),
            ],
          ),
        ),
      );
    } finally {
      // Keep the controllers alive until the dialog's closing transition has
      // finished painting. Disposing them immediately after Navigator.pop can
      // leave the outgoing route trying to render a disposed controller.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      approvedController.dispose();
      ceilingController.dispose();
      thresholdController.dispose();
      momoController.dispose();
      toleranceController.dispose();
      expiryController.dispose();
      autoApprovalController.dispose();
    }
  }

  Widget _cycleAmountField({
    required TextEditingController controller,
    required String label,
    required String hint,
    String? Function(String?)? validator,
  }) => _cycleTextField(
    controller: controller,
    label: label,
    hint: hint,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    validator: validator,
  );

  Widget _cycleTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) => TextFormField(
    controller: controller,
    keyboardType: keyboardType,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: validator,
    decoration: InputDecoration(labelText: label, hintText: hint),
  );

  double? _strictAmount(String value) {
    final parsed = double.tryParse(
      value.replaceAll(',', '').replaceAll('GH¢', '').trim(),
    );
    return parsed == null || parsed < 0 ? null : parsed;
  }

  static final _moneyInputFormat = RegExp(
    r'^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d{1,2})?$',
  );

  double? _exactMoneyInput(String value) {
    if (!_moneyInputFormat.hasMatch(value.trim())) return null;
    final amount = _strictAmount(value);
    return amount != null && amount.isFinite ? amount : null;
  }

  Future<bool> _runFinanceMutation({
    required Future<dynamic> Function() request,
    required String successMessage,
  }) async {
    try {
      await request();
      await _reloadFinanceRecords();
      if (mounted) _snack(successMessage);
      return true;
    } on FinanceApiException catch (error) {
      if (mounted) _snack(error.message);
      return false;
    } catch (_) {
      if (mounted) _snack('The finance action could not be completed.');
      return false;
    }
  }

  int? _termIdFromContext(Map<String, dynamic> context) {
    for (final candidate in [
      context,
      _asMap(context['academicTerm']),
      _asMap(context['currentAcademicTerm']),
      _asMap(context['term']),
    ]) {
      final id = _asInt(candidate['id'] ?? candidate['academicTermId']);
      if (id > 0) return id;
    }
    return null;
  }

  _SchoolExpenseSettings _settingsFromCycle(Map<String, dynamic> cycle) {
    return _SchoolExpenseSettings(
      cycleId: _nullableServerId(cycle['id']),
      floatApprovedAmount: _asDouble(cycle['floatApprovedAmount']),
      floatCeiling: _asDouble(cycle['floatCeiling']),
      floatThreshold: _asDouble(cycle['floatThreshold']),
      autoApprovePettyCash: _asBool(cycle['autoApprovePettyCash']),
      autoApprovalLimit: _asDouble(cycle['autoApprovalLimit']),
      captureTransactionFees: _asBool(cycle['captureTransactionFees']),
      selfDisburse: _asBool(cycle['selfDisburse']),
      varianceTolerancePercent: _asDouble(cycle['varianceTolerancePercent']),
      requisitionExpiryDays: _asInt(cycle['requisitionExpiryDays']),
      momoWalletNumber: _asText(cycle['momoWalletNumber']),
    );
  }

  ({
    List<_ExpenseRecord> expenses,
    List<_RefundRecord> refunds,
    List<_ExpenseReversal> reversals,
    List<Map<String, dynamic>> openingBalances,
  })
  _parseExpenseTransactions(dynamic response) {
    final expenses = <_ExpenseRecord>[];
    final refundMaps = <Map<String, dynamic>>[];
    final reversals = <_ExpenseReversal>[];
    final openingBalances = <Map<String, dynamic>>[];
    for (final transaction in _pageContent(response).map(_asMap)) {
      switch (_asText(transaction['transactionType']).toUpperCase()) {
        case 'OPENING_BALANCE':
          openingBalances.add(transaction);
        case 'EXPENSE':
          expenses.add(_expenseFromMap(transaction));
        case 'EXPENSE_REFUND':
          // Older responses omitted the status for received refunds.
          final status = _asText(transaction['status']).toUpperCase();
          if (status.isEmpty || status == 'COMPLETE' || status == 'COMPLETED') {
            refundMaps.add(transaction);
          }
        case 'EXPENSE_REVERSAL':
          reversals.add(_expenseReversalFromMap(transaction));
      }
    }

    final byId = <int, _ExpenseRecord>{
      for (final expense in expenses)
        if (expense.serverId != null) expense.serverId!: expense,
    };
    final refunds = <_RefundRecord>[];
    for (final item in refundMaps) {
      final parentId = _asInt(item['parentTransactionId']);
      final original = byId[parentId];
      final refund = _RefundRecord(
        serverId: _nullableServerId(item['id']),
        refundId: _asText(item['transactionCode'] ?? item['id']),
        originalTransactionId: parentId,
        originalExpenseId: original?.expenseId ?? 'Expense #$parentId',
        originalDescription:
            original?.description ?? _asText(item['description']),
        payee: original?.payee ?? _asText(item['vendor']),
        amount: _asDouble(item['actualAmount']).abs(),
        receivedDate: _asDate(item['transactionDate'] ?? item['createdAt']),
        academicTermId: _nullableServerId(item['academicTermId']),
        paymentMethod: _refundPaymentMethodLabel(
          _asText(item['paymentChannel']),
        ),
        destination: _refundDestinationLabel(item),
        reference: _asText(item['receiptNumber']),
        reason: _asText(item['notes']),
        recordedBy: _asText(item['createdBy'], fallback: 'Not recorded'),
      );
      refunds.add(refund);
      original?.refunds.add(refund);
    }
    for (final expense in expenses) {
      if (expense.refunds.isNotEmpty &&
          expense.status != _ExpenseStatus.reversed) {
        expense.status = expense.refundedAmount >= expense.amount
            ? _ExpenseStatus.fullyRefunded
            : _ExpenseStatus.partiallyRefunded;
      }
    }
    for (final reversal in reversals) {
      final original = byId[reversal.parentTransactionId];
      if (original == null) continue;
      original.reversals.add(reversal);
      if (reversal.status == _ExpenseReversalStatus.approved) {
        original.reversal = reversal;
        original.status = _ExpenseStatus.reversed;
      } else if (reversal.status == _ExpenseReversalStatus.pending &&
          original.status != _ExpenseStatus.reversed) {
        original.reversal = reversal;
        original.status = _ExpenseStatus.pendingReversal;
      }
    }
    return (
      expenses: expenses,
      refunds: refunds,
      reversals: reversals,
      openingBalances: openingBalances,
    );
  }

  static const _refundPaymentMethods = {
    'BANK_TRANSFER': 'Bank transfer',
    'CARD': 'Card refund',
    'CASH': 'Cash received',
    'CASH_DEPOSIT': 'Cash deposit',
    'CHEQUE': 'Cheque',
    'DIRECT_MOMO': 'School MoMo',
  };

  String _refundPaymentMethodLabel(String value) =>
      _refundPaymentMethods[value.toUpperCase()] ??
      (value.isEmpty ? 'Not recorded' : value);

  String _refundDestinationLabel(Map<String, dynamic> value) {
    final destination = _asText(value['destinationPocket']).toUpperCase();
    if (destination == 'SCHOOL_FUNDS') return 'School funds';
    final legacyPocket = _asText(value['sourcePocket']).toUpperCase();
    if (legacyPocket == 'CASH') return 'Petty cash · Cash (legacy)';
    if (legacyPocket == 'MOMO') return 'Petty cash · MoMo (legacy)';
    return 'School funds';
  }

  _ExpenseReversal _expenseReversalFromMap(Map<String, dynamic> value) {
    return _ExpenseReversal(
      serverId: _nullableServerId(value['id']),
      reference: _asText(value['transactionCode'] ?? value['id']),
      parentTransactionId: _asInt(value['parentTransactionId']),
      academicTermId: _nullableServerId(value['academicTermId']),
      amount: _asDouble(
        value['requestedAmount'] ??
            value['approvedAmount'] ??
            value['actualAmount'],
      ).abs(),
      reasonCode: _asText(value['category'], fallback: 'OTHER_RECORDING_ERROR'),
      notes: _asText(value['notes']),
      recordedBy: _asText(
        value['createdBy'] ?? value['requesterName'],
        fallback: 'Not recorded',
      ),
      status: _expenseReversalStatus(value['status']),
      requester: _asText(value['requesterName'] ?? value['createdBy']),
      requesterUserId: _nullableServerId(value['requesterUserId']),
      approver: _asText(value['approverName'], fallback: 'Not assigned'),
      approverUserId: _nullableServerId(value['approverUserId']),
      decidedBy: _nullableText(value['confirmedBy'] ?? value['approvedBy']),
      requestedAt: _asDate(value['createdAt'] ?? value['transactionDate']),
      decidedAt: _nullableDate(value['confirmedAt']),
    );
  }

  _ExpenseRecord _expenseFromMap(Map<String, dynamic> value) {
    final status = _expenseStatus(value['status']);
    final sourcePocket = _asText(value['sourcePocket']).toUpperCase();
    final receiptFileName = _asText(value['receiptFileName']);
    final paymentMethod = _nullableText(value['paymentChannel']);
    final channel = _paymentChannel(paymentMethod, sourcePocket: sourcePocket);
    return _ExpenseRecord(
      purchase: _PurchaseDetails.fromJson(value['purchaseDetails']),
      serverId: _nullableServerId(value['id']),
      expenseId: _asText(value['transactionCode'] ?? value['id']),
      requisitionId: _nullableText(value['requisitionId']),
      description: _asText(value['description']),
      category: _asText(value['category'], fallback: 'Uncategorised'),
      payee: _asText(value['vendor'], fallback: 'Not provided'),
      recordedBy: _asText(value['createdBy'], fallback: 'Not recorded'),
      recordedPaymentMethod: switch (paymentMethod?.toUpperCase()) {
        'SCHOOL_CASH' || 'CASH' => 'Cash',
        'CARD' => 'Card',
        final code when code == channel.apiValue => channel.label,
        _ => paymentMethod,
      },
      amount: _asDouble(
        value['actualAmount'] ??
            value['approvedAmount'] ??
            value['requestedAmount'],
      ),
      requestedAmount: _nullableDouble(value['requestedAmount']),
      approvedAmount: _nullableDouble(
        value['approvedAmount'] ??
            (_asBool(value['requiresRatification'])
                ? value['requestedAmount']
                : null),
      ),
      transactionDate: _asDate(value['transactionDate'] ?? value['createdAt']),
      source: sourcePocket.contains('CASH') || sourcePocket.contains('MOMO')
          ? _ExpenseSource.pettyCash
          : _ExpenseSource.direct,
      channel: channel,
      status: status,
      receiptNumber: _asText(value['receiptNumber']),
      receiptFileName: receiptFileName,
      hasReceiptAttachment:
          receiptFileName.isNotEmpty ||
          _asText(value['receiptStorageKey']).isNotEmpty,
      notes: _asText(value['notes']),
      linkedExpenseId: _nullableText(value['parentTransactionId']),
      momoFee: _asDouble(value['feeAmount']),
      isEmergency:
          _asBool(value['emergency']) ||
          _asBool(value['requiresRatification']) ||
          status == _ExpenseStatus.pendingRatification ||
          status == _ExpenseStatus.ratified,
      approvalStatus: status == _ExpenseStatus.ratified
          ? _ExpenseApprovalStatus.ratified
          : status == _ExpenseStatus.pendingRatification
          ? _ExpenseApprovalStatus.pendingRatification
          : _asBool(value['requiresRatification'])
          ? _ExpenseApprovalStatus.ratified
          : _ExpenseApprovalStatus.approved,
      varianceStatus: status == _ExpenseStatus.pendingVarianceReview
          ? _VarianceStatus.pendingReview
          : _VarianceStatus.none,
    );
  }

  List<_RequisitionRecord> _requisitionRecords(dynamic response) {
    return _pageContent(response).map((value) {
      final item = _asMap(value);
      final expiresAt = _asDate(item['expiresAt']);
      var status = _requisitionStatus(item['status']);
      final funding = _fundingSource(item['fundingSource']);
      final advance =
          _asBool(item['advanceToRequester']) ||
          (status == _RequisitionStatus.pending &&
              funding == _FundingSource.schoolFunds &&
              !_asBool(item['emergency']) &&
              item['shopRefundId'] == null);
      final pettyCashPocket = switch (_nullableText(item['pettyCashPocket'])) {
        'CASH' => _PaymentChannel.floatCash,
        'MOMO' => _PaymentChannel.floatMomo,
        _ => null,
      };
      if (_hasUsableDate(expiresAt) &&
          DateTime.now().isAfter(expiresAt) &&
          (status == _RequisitionStatus.pending ||
              status == _RequisitionStatus.awaitingRelease ||
              status == _RequisitionStatus.approved)) {
        status = _RequisitionStatus.expired;
      }
      if ((advance || pettyCashPocket != null) &&
          status == _RequisitionStatus.approved) {
        status = _RequisitionStatus.awaitingSpend;
      }
      return _RequisitionRecord(
        purchase: _PurchaseDetails.fromJson(item['purchaseDetails']),
        serverId: _nullableServerId(item['id']),
        shopRefundId: _nullableServerId(item['shopRefundId']),
        advanceToRequester: advance,
        pettyCashPocket: pettyCashPocket,
        advanceDisburserId: _nullableServerId(item['advanceDisburserId']),
        advanceDisburserName: _nullableText(item['advanceDisburserName']),
        advanceChannel: _nullableText(item['advanceChannel']),
        advanceAmount: _nullableDouble(item['advanceAmount']),
        advanceReference: _nullableText(item['advanceReference']),
        advanceReportedAmount: _nullableDouble(item['advanceReportedAmount']),
        advanceChangeAmount: _nullableDouble(item['advanceChangeAmount']),
        id: _asText(item['requisitionCode'] ?? item['id']),
        title: _asText(item['description']),
        category: _asText(item['category'], fallback: 'Uncategorised'),
        payee: _asText(item['vendor'], fallback: 'Not provided'),
        requestedBy:
            _nullableText(item['requesterName']) ??
            _asText(item['requestedBy'], fallback: 'Not provided'),
        requesterUserId: _nullableServerId(item['requesterUserId']),
        approver: item['approvedBy'] == 'SYSTEM_AUTO_APPROVAL'
            ? 'Automatic approval'
            : _nullableText(item['approverName']),
        approverUserId: _nullableServerId(item['approverUserId']),
        requestedAmount: _asDouble(item['requestedAmount']),
        approvedAmount: _nullableDouble(item['approvedAmount']),
        requestedAt: _asDate(item['requestedAt'] ?? item['createdAt']),
        approvedAt: _nullableDate(item['approvedAt']),
        updatedAt: _asDate(item['updatedAt'] ?? item['createdAt']),
        expiresAt: expiresAt,
        status: status,
        fundingSource: funding,
        fundingUnselected: item['fundingSource'] == 'UNSELECTED',
        notes: _asText(item['notes'] ?? item['reason']),
        isEmergency: _asBool(item['emergency']),
        verbalApprover: _nullableText(item['verbalApprover']),
      );
    }).toList();
  }

  List<_TopUpRequest> _topUpRecords(dynamic response) {
    final records = _pageContent(response).map((value) {
      final item = _asMap(value);
      final status = _topUpStatus(item['status']);
      return _TopUpRequest(
        serverId: _nullableServerId(item['id']),
        requestId: _asText(
          item['transactionCode'] ??
              item['topUpCode'] ??
              item['requestCode'] ??
              item['id'],
        ),
        requestedAmount: _asDouble(item['requestedAmount']),
        approvedAmount:
            status == _TopUpStatus.pending ||
                status == _TopUpStatus.queried ||
                status == _TopUpStatus.declined
            ? null
            : _nullableDouble(item['approvedAmount']),
        requestedAt: _asDate(item['requestedAt'] ?? item['createdAt']),
        expensesCount: _asInt(item['expensesCount']),
        status: status,
        approvedAt: _nullableDate(item['approvedAt']),
        updatedAt: _asDate(item['updatedAt'] ?? item['createdAt']),
        confirmedAt: _nullableDate(item['confirmedAt']),
        disbursedAt: _nullableDate(item['disbursedAt']),
        actualReceived:
            status == _TopUpStatus.confirmed ||
                status == _TopUpStatus.confirmedWithDiscrepancy
            ? _nullableDouble(item['actualAmount'] ?? item['actualReceived'])
            : null,
        requester: _asText(
          item['requesterName'] ?? item['createdBy'],
          fallback: 'Not recorded',
        ),
        requesterUserId: _nullableServerId(item['requesterUserId']),
        approver: _nullableText(item['approverName']),
        approverUserId: _nullableServerId(item['approverUserId']),
        disburser: _nullableText(item['disburserName']),
        disburserUserId: _nullableServerId(item['disburserUserId']),
        receiver: _nullableText(item['receiverName']),
        receiverUserId: _nullableServerId(item['receiverUserId']),
        cashAmount: _nullableDouble(item['cashAmount']),
        momoAmount: _nullableDouble(item['momoAmount']),
        momoWalletNumber: _nullableText(item['momoWalletNumber']),
      );
    }).toList();
    records.sort((a, b) {
      final byDate = b.requestedAt.compareTo(a.requestedAt);
      if (byDate != 0) return byDate;
      return (b.serverId ?? 0).compareTo(a.serverId ?? 0);
    });
    return records;
  }

  List<_FinanceActor> _financeActors(dynamic value) =>
      (value is List ? value : const [])
          .map((entry) => _asMap(entry))
          .map(
            (entry) => _FinanceActor(
              id: _asInt(entry['id']),
              name: _asText(entry['name'], fallback: 'Unnamed user'),
              username: _asText(entry['username']),
              role: _asText(entry['role']),
            ),
          )
          .where((entry) => entry.id > 0)
          .toList();

  List<_FinanceActor> get _reconciliationAssignees {
    final actorsById = <int, _FinanceActor>{};
    for (final actor in [..._topUpApprovers, ..._topUpDisbursers]) {
      if (!_isCurrentUser(actor.id)) actorsById[actor.id] = actor;
    }
    final actors = actorsById.values.toList()
      ..sort((left, right) => left.name.compareTo(right.name));
    return actors;
  }

  List<_FinanceHistoryEntry> _financeHistoryEntries(dynamic value) =>
      (value is List ? value : const [])
          .map((entry) => _asMap(entry))
          .map(
            (entry) => _FinanceHistoryEntry(
              eventType: _asText(entry['eventType'], fallback: 'NOTE'),
              author: _asText(entry['author'], fallback: 'System'),
              note: _asText(entry['note']),
              amount: _nullableDouble(entry['eventAmount']),
              createdAt: _asDate(entry['createdAt']),
            ),
          )
          .toList();

  List<_PocketTransfer> _transferRecords(dynamic response) {
    return _pageContent(response)
        .where(
          (value) => _asText(
            _asMap(value)['transactionType'],
          ).toUpperCase().contains('TRANSFER'),
        )
        .map((value) {
          final item = _asMap(value);
          return _PocketTransfer(
            id: _asText(item['transactionCode'] ?? item['id']),
            fromPocket: _asText(item['sourcePocket']),
            toPocket: _asText(item['destinationPocket']),
            amount: _asDouble(item['actualAmount'] ?? item['requestedAmount']),
            fee: _asDouble(item['feeAmount']),
            reference: _asText(item['receiptNumber'] ?? item['notes']),
            date: _asDate(item['transactionDate'] ?? item['createdAt']),
          );
        })
        .toList();
  }

  List<_ReconciliationRecord> _reconciliationRecords(dynamic response) {
    return _pageContent(response).map((value) {
      final item = _asMap(value);
      return _ReconciliationRecord(
        serverId: _nullableServerId(item['id']),
        reference: _asText(item['reconciliationCode'] ?? item['id']),
        requestedAt: _asDate(item['requestedAt'] ?? item['createdAt']),
        requestedBy: _asText(item['requestedBy'], fallback: 'Not provided'),
        requestedByUserId: _nullableServerId(item['requestedByUserId']),
        reviewedBy: _nullableText(item['reviewedBy']),
        reviewedAt: _nullableDate(item['reviewedAt']),
        assignedTo: _asText(item['assignedTo'], fallback: 'Not assigned'),
        assignedToUserId: _nullableServerId(item['assignedToUserId']),
        reason: _asText(item['reason']),
        status: _reconciliationStatus(item['status']),
        expectedCash: _nullableDouble(item['expectedCash']),
        expectedMomo: _nullableDouble(item['expectedMomo']),
        startedAt: _nullableDate(item['startedAt']),
        startedBy: _nullableText(item['startedBy']),
        actualCash: _nullableDouble(item['actualCash']),
        actualMomo: _nullableDouble(item['actualMomo']),
        confirmedAt: _nullableDate(item['confirmedAt']),
        confirmedBy: _nullableText(item['confirmedBy']),
        notes: _asText(item['confirmationNotes']),
        evidenceReference: _asText(item['evidenceReference']),
        varianceResolution: _asText(item['resolutionType']),
        varianceResolvedAt: _nullableDate(item['closedAt']),
        varianceResolvedBy: _nullableText(item['closedBy']),
      );
    }).toList();
  }

  List<_FinancialFollowUp> _followUpRecords(dynamic response) {
    return _pageContent(response).map((value) {
      final item = _asMap(value);
      final related = _followUpRelatedRecord(item);
      return _FinancialFollowUp(
        serverId: _nullableServerId(item['id']),
        cycleId: _nullableServerId(item['cycleId']),
        reference: _asText(item['followUpCode'] ?? item['id']),
        type: _followUpType(item['type']),
        relatedReference: related.reference,
        funding: switch (item['fundingSource']) {
          'SCHOOL_FUNDS' => _FundingSource.schoolFunds,
          'PETTY_CASH' => _FundingSource.pettyCash,
          _ => item.containsKey('fundingSource') ? null : related.funding,
        },
        relatedTransactionId: _nullableServerId(item['transactionId']),
        owner: _asText(item['responsibleParty'], fallback: 'Not assigned'),
        amount: _asDouble(item['amount']),
        createdAt: _asDate(item['createdAt']),
        dueDate: _nullableDate(item['dueDate']),
        summary: _asText(item['description']),
        status: _followUpStatus(item['status']),
        resolution: _asText(item['resolutionNotes']).isEmpty
            ? null
            : _FollowUpNote(
                author: _asText(item['closedBy'], fallback: 'System'),
                createdAt: _asDate(item['closedAt'] ?? item['createdAt']),
                text: _asText(item['resolutionNotes']),
              ),
      );
    }).toList();
  }

  ({String reference, _FundingSource? funding}) _followUpRelatedRecord(
    Map<String, dynamic> item,
  ) {
    final reconciliationId = _nullableServerId(item['reconciliationId']);
    if (reconciliationId != null) {
      for (final reconciliation in _reconciliations) {
        if (reconciliation.serverId == reconciliationId) {
          return (
            reference: reconciliation.reference,
            funding: _FundingSource.pettyCash,
          );
        }
      }
      return (
        reference: '$reconciliationId',
        funding: _FundingSource.pettyCash,
      );
    }

    final transactionId = _nullableServerId(item['transactionId']);
    if (transactionId != null) {
      for (final expense in _expenses) {
        if (expense.serverId == transactionId) {
          return (
            reference: expense.expenseId,
            funding: expense.source == _ExpenseSource.pettyCash
                ? _FundingSource.pettyCash
                : _FundingSource.schoolFunds,
          );
        }
      }
      for (final topUp in _topUps) {
        if (topUp.serverId == transactionId) {
          return (
            reference: topUp.requestId,
            funding: _FundingSource.pettyCash,
          );
        }
      }
    }

    return (
      reference: _asText(item['transactionId'], fallback: 'Not linked'),
      funding: item['type'] == 'FLOAT_OVERAGE'
          ? _FundingSource.pettyCash
          : null,
    );
  }

  Future<void> _loadShopRefundCount() async {
    if (_loadingShopRefundCount) return;
    _loadingShopRefundCount = true;
    try {
      final rows = await ShopRefundRegister.load(
        _financeApi,
        widget.customSchoolId,
      );
      if (mounted) {
        setState(
          () => _shopRefundPendingCount = rows
              .where((row) => row['status'] == 'REFUND_PENDING')
              .length,
        );
      }
    } catch (_) {
      // The dedicated register reports errors without preventing expense access.
    } finally {
      _loadingShopRefundCount = false;
    }
  }

  Widget _shopRefundsShortcut() => Align(
    alignment: Alignment.centerRight,
    child: TextButton.icon(
      key: const ValueKey('open-shop-refund-register'),
      onPressed: _showShopRefunds,
      icon: const Icon(Icons.assignment_return_outlined),
      label: Text(
        _shopRefundPendingCount > 0
            ? 'Shop refunds ($_shopRefundPendingCount)'
            : 'Shop refunds',
      ),
    ),
  );

  void _showShopRefunds() => setState(() {
    _financeLedgerPage = null;
    _tab = _ExpenseTab.shopRefunds;
  });

  Widget _shopRefundRegister() => ShopRefundRegister(
    api: _financeApi,
    schoolId: widget.customSchoolId,
    onPendingCountChanged: (count) {
      if (mounted) setState(() => _shopRefundPendingCount = count);
    },
  );

  @override
  Widget build(BuildContext context) {
    final showingShopRefunds =
        _canViewAllFinance && _tab == _ExpenseTab.shopRefunds;
    if (_isLoadingFinance && !showingShopRefunds) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(48),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_requiresCycleSetup && _academicTermId != null && !showingShopRefunds) {
      return _canViewAllFinance
          ? Column(
              children: [
                _shopRefundsShortcut(),
                Expanded(child: _buildCycleSetupState()),
              ],
            )
          : _buildCycleSetupState();
    }
    if (_financeLoadError != null && !showingShopRefunds) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.cloud_off_outlined,
                      size: 42,
                      color: AppColors.red,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Unable to load expenses and petty cash',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.text,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _financeLoadError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                    const SizedBox(height: 20),
                    if (_canViewAllFinance) _shopRefundsShortcut(),
                    FilledButton.icon(
                      onPressed: _loadFinanceWorkspace,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final activeReconciliation = _activeReconciliation;
    final compact = MediaQuery.sizeOf(context).width < 700;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : 24,
        compact ? 20 : 28,
        compact ? 16 : 24,
        48,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          if (_financeLedgerPage == null && _tab == _ExpenseTab.overview)
            for (final item in _requisitions.where(
              (item) =>
                  (item.status == _RequisitionStatus.changeDisputed &&
                      _isCurrentUser(item.requesterUserId)) ||
                  _advanceTask(item) == _AdvanceAction.confirmChange,
            ))
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: item.status == _RequisitionStatus.changeDisputed
                    ? RequisitionChangeNotice.discrepancy(
                        reference: item.id,
                        title: item.title,
                        onOpen: () => _openRequisitionWorkspace(item),
                      )
                    : RequisitionChangeNotice.returned(
                        reference: item.id,
                        title: item.title,
                        amount: item.advanceChangeAmount,
                        onOpen: () => _openChangeDialog(
                          item,
                          _AdvanceAction.confirmChange,
                        ),
                      ),
              ),
          if (_financeLedgerPage == null)
            for (final request in _reconciliations.where(
              (item) => _isAssignedCount(item) || _isAssignedReview(item),
            ))
              _assignedReconciliationNotice(request),
          if (_financeLedgerPage == null &&
              _overdueFundsConfirmations.isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildFundsConfirmationReminder(),
          ],
          if (_financeLedgerPage == null) ...[
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _buildTabs(),
                if (_tab != _ExpenseTab.pettyCash)
                  TextButton(
                    onPressed: _showSpendingPolicy,
                    child: const Text('View spending policy'),
                  ),
              ],
            ),
            if (activeReconciliation != null) ...[
              const SizedBox(height: 16),
              _InlineNotice(
                icon: Icons.info_outline,
                color: AppColors.blue,
                text:
                    'A reconciliation count is in progress (${activeReconciliation.reference}). Record any new Cash or MoMo movement carefully. Restart the count if the system balance changes before it is confirmed.',
              ),
            ],
            const SizedBox(height: 22),
            _buildCurrentTab(),
          ] else ...[
            const SizedBox(height: 26),
            _buildFinanceLedgerPage(),
          ],
        ],
      ),
    );
  }

  Widget _buildFinanceLedgerPage() {
    switch (_financeLedgerPage!) {
      case _FinanceLedgerPage.topUps:
        return _buildTopUpLedgerPage();
      case _FinanceLedgerPage.topUpDetail:
        final topUp = _selectedTopUp;
        return topUp == null
            ? _buildTopUpLedgerPage()
            : _buildTopUpDetailPage(topUp);
      case _FinanceLedgerPage.transfers:
        return _buildTransferLedgerPage();
      case _FinanceLedgerPage.reconciliationDetail:
        final reconciliation = _selectedReconciliation;
        return reconciliation == null
            ? _buildReconciliationsTab()
            : _buildReconciliationDetailPage(reconciliation);
      case _FinanceLedgerPage.refunds:
        return _buildRefundRegisterPage();
    }
  }

  Widget _buildLedgerBackButton(String label, {VoidCallback? onPressed}) {
    return TextButton.icon(
      onPressed: onPressed ?? () => setState(() => _financeLedgerPage = null),
      icon: const Icon(Icons.arrow_back_rounded),
      label: Text(label),
    );
  }

  Widget _refreshFinanceButton() {
    final page = switch (_financeLedgerPage) {
      _FinanceLedgerPage.topUps => 'top-up history',
      _FinanceLedgerPage.topUpDetail => 'top-up',
      _FinanceLedgerPage.transfers => 'pocket transfers',
      _FinanceLedgerPage.reconciliationDetail => 'reconciliation',
      _FinanceLedgerPage.refunds => 'refund register',
      null when _requiresCycleSetup => 'petty cash setup',
      null when _tab == _ExpenseTab.pettyCash => _pettyCashSection.label,
      null => _tab.label,
    };
    return IconButton(
      key: const ValueKey('refresh-finance-page'),
      tooltip: 'Refresh $page',
      onPressed: _isRefreshingFinance || _isLoadingRefundRegister
          ? null
          : _refreshFinancePage,
      icon: _isRefreshingFinance
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh_rounded),
    );
  }

  Widget _buildHeader() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _canViewAllFinance
                  ? 'Expenses & Petty Cash'
                  : 'My Requisitions & Expenses',
              style: TextStyle(
                fontSize: compact ? 28 : 30,
                fontWeight: FontWeight.w800,
                color: _text,
              ),
            ),
            if (!_canViewAllFinance) ...[
              const SizedBox(height: 6),
              const Text(
                'Request school spending and follow your own approved expenses.',
                style: TextStyle(fontSize: 15, color: _muted),
              ),
            ],
          ],
        );
        final showActions =
            _financeLedgerPage != _FinanceLedgerPage.reconciliationDetail &&
            _financeLedgerPage != _FinanceLedgerPage.topUpDetail &&
            _financeLedgerPage != _FinanceLedgerPage.refunds;
        // The shop refund register has its own refresh action.
        final refresh = _tab == _ExpenseTab.shopRefunds
            ? null
            : _refreshFinanceButton();
        final actions = <Widget>[
          if (showActions &&
              _tab != _ExpenseTab.pettyCash &&
              _canApproveFinance)
            OutlinedButton.icon(
              onPressed: _openReconciliationRequestDialog,
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Request reconciliation'),
            ),
          if (showActions)
            FilledButton.icon(
              onPressed: _openCreateRequisitionDialog,
              icon: const Icon(Icons.playlist_add_rounded),
              label: const Text('New requisition'),
              style: _primaryButtonStyle(),
            ),
        ];
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: heading),
                  if (refresh != null) refresh,
                ],
              ),
              if (actions.isNotEmpty) const SizedBox(height: 16),
              for (var index = 0; index < actions.length; index++) ...[
                SizedBox(width: double.infinity, child: actions[index]),
                if (index != actions.length - 1) const SizedBox(height: 10),
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: heading),
            if (actions.isNotEmpty) const SizedBox(width: 20),
            Wrap(spacing: 10, runSpacing: 10, children: actions),
            if (refresh != null) ...[const SizedBox(width: 8), refresh],
          ],
        );
      },
    );
  }

  static const _spendingPolicy =
      'Get approval for a requisition before making a regular payment. '
      'For emergency spending, record verbal authorisation before payment '
      'and obtain formal approval afterwards.';

  void _showSpendingPolicy() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Spending policy'),
        content: const Text(_spendingPolicy),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _assignedReconciliationNotice(_ReconciliationRecord request) {
    const color = Color(0xFFA61B25);
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F1),
        border: Border.all(color: const Color(0xFFF1B9BB)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            _isAssignedReview(request)
                ? 'Confirm count · ${request.reference} · ${request.assignedTo}'
                : 'Reconciliation requested · ${request.reference}',
            style: const TextStyle(color: color, fontWeight: FontWeight.w800),
          ),
          TextButton(
            onPressed: () => _openReconciliationDetail(request),
            style: TextButton.styleFrom(foregroundColor: color),
            child: const Text('View reconciliation'),
          ),
        ],
      ),
    );
  }

  Widget _buildFundsConfirmationReminder() {
    final records = _overdueFundsConfirmations;
    final oldest = records.first;
    final lateBy = _confirmationLateByMinutes(oldest);
    final multiple = records.length > 1;
    return Container(
      key: const ValueKey('overdue-funds-confirmation-banner'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEEEE),
        border: Border.all(color: const Color(0xFFFFB7B7)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(
            Icons.notification_important_outlined,
            color: AppColors.red,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  multiple
                      ? '${records.length} funds-received confirmations are overdue'
                      : 'Funds-received confirmation overdue',
                  style: const TextStyle(
                    color: AppColors.red,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  displayPublicIds(
                    '${oldest.requestId} has not been confirmed by the receiver. Late by $lateBy ${lateBy == 1 ? 'minute' : 'minutes'}.',
                  ),
                  style: const TextStyle(color: AppColors.text),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            onPressed: () => _openTopUpDetailPage(oldest),
            child: Text(multiple ? 'Review oldest' : 'Review now'),
          ),
        ],
      ),
    );
  }

  Widget _buildTabs() {
    final pendingRequisitions = _pendingRequisitionCount;
    final pendingApprovals = _pendingApprovalCount;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final tab in _visibleTabs)
            _TabPill(
              label: tab.label,
              active: _tab == tab,
              badgeCount: switch (tab) {
                _ExpenseTab.requisitions => pendingRequisitions,
                _ExpenseTab.approvals => pendingApprovals,
                _ExpenseTab.shopRefunds => _shopRefundPendingCount,
                _ExpenseTab.pettyCash => _pettyCashPendingCount,
                _ExpenseTab.followUps => _openFollowUpCount,
                _ => 0,
              },
              badgeMessage: switch (tab) {
                _ExpenseTab.requisitions =>
                  '$pendingRequisitions ${pendingRequisitions == 1 ? 'requisition' : 'requisitions'} awaiting approval',
                _ExpenseTab.approvals => _pendingItemLabel(
                  pendingApprovals,
                  'finance action',
                  'finance actions',
                ),
                _ExpenseTab.pettyCash => _pettyCashBadgeMessage,
                _ExpenseTab.followUps => _pendingItemLabel(
                  _openFollowUpCount,
                  'financial follow-up',
                  'financial follow-ups',
                ),
                _ => null,
              },
              onTap: () => setState(() => _tab = tab),
            ),
        ],
      ),
    );
  }

  Widget _buildCurrentTab() {
    switch (_tab) {
      case _ExpenseTab.overview:
        return _buildOverviewTab();
      case _ExpenseTab.requisitions:
        return _buildRequisitionsTab();
      case _ExpenseTab.myExpenses:
        return _buildExpenseRegister(
          title: 'My expenses',
          subtitle:
              'Expenses recorded from your approved requisitions. Open a record to view its full audit trail.',
          source: null,
          allowFinancialActions: false,
        );
      case _ExpenseTab.schoolExpenses:
        return _buildSchoolExpensesTab();
      case _ExpenseTab.pettyCash:
        return _buildPettyCashTab();
      case _ExpenseTab.followUps:
        return _buildFinancialFollowUpsTab();
      case _ExpenseTab.approvals:
        return _buildApprovalsTab();
      case _ExpenseTab.history:
        return _transactionHistory();
      case _ExpenseTab.reports:
        return _buildReportsTab();
      case _ExpenseTab.shopRefunds:
        return _shopRefundRegister();
    }
  }

  Widget _buildOverviewTab() {
    final alerts = _buildAttentionItems();
    final recent = _recentExpenses;
    final pettySpend = _netSpend(
      _expenses.where((item) => item.source == _ExpenseSource.pettyCash),
    );
    final schoolSpend = _netSpend(
      _expenses.where((item) => item.source == _ExpenseSource.direct),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (alerts.isNotEmpty) ...[...alerts, const SizedBox(height: 14)],
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth < 650
                ? constraints.maxWidth
                : (constraints.maxWidth - 16) / 2;
            return Wrap(
              spacing: 16,
              runSpacing: 12,
              children: [
                _CompactMetricCard(
                  width: width,
                  title: 'Petty cash balance',
                  value: _money(_totalFloatBalance),
                  subtitle:
                      'Cash ${_money(_cashBalance)} · MoMo ${_money(_momoBalance)}',
                ),
                _CompactMetricCard(
                  width: width,
                  title: 'Net spending this term',
                  value: _money(_netSpend(_expenses)),
                  subtitle:
                      'School funds ${_money(schoolSpend)} · Petty cash ${_money(pettySpend)}',
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        _SectionCard(
          title: 'Recent expenses',
          trailing: Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: () =>
                    setState(() => _tab = _ExpenseTab.schoolExpenses),
                child: const Text('School Expenses'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _tab = _ExpenseTab.pettyCash;
                  _pettyCashSection = _PettyCashSection.workspace;
                }),
                child: const Text('Petty Cash Expenses'),
              ),
            ],
          ),
          child: recent.isEmpty
              ? const Text('No expenses have been recorded yet.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Net spend',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: _muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    ...recent.map(_expenseListTile),
                  ],
                ),
        ),
      ],
    );
  }

  List<Widget> _buildAttentionItems() {
    Widget notice(String message, String label, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        spacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(message, style: const TextStyle(fontWeight: FontWeight.w700)),
          TextButton(onPressed: onTap, child: Text(label)),
        ],
      ),
    );

    final pending =
        _reconciliations
            .where(
              (item) =>
                  item.status == _ReconciliationStatus.requested &&
                  !_isAssignedCount(item),
            )
            .toList()
          ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
    final approvals = _pendingApprovalCount;
    return [
      for (final request in pending)
        notice(
          'Awaiting count · ${request.reference} · ${request.assignedTo}',
          'View reconciliation',
          () => _openReconciliationDetail(request),
        ),
      if (approvals > 0)
        notice(
          _pendingItemLabel(approvals, 'finance action', 'finance actions'),
          'View approvals',
          () => setState(() => _tab = _ExpenseTab.approvals),
        ),
      if (_float.status == _FloatStatus.active &&
          _totalFloatBalance <= _settings.floatThreshold)
        notice(
          'Petty cash balance ${_money(_totalFloatBalance)} · Top-up threshold ${_money(_settings.floatThreshold)}',
          'View petty cash',
          () => setState(() {
            _tab = _ExpenseTab.pettyCash;
            _pettyCashSection = _PettyCashSection.workspace;
          }),
        ),
    ];
  }

  Future<List<FeeAcademicTermOption>>? _historyTerms;

  Future<List<FeeAcademicTermOption>> _academicTerms() async {
    final response = await _financeApi.get(
      '/api/academic-terms',
      query: {'customSchoolId': widget.customSchoolId},
    );
    return _pageContent(response)
        .map((item) => FeeAcademicTermOption.fromJson(_asMap(item)))
        .where((term) => term.id > 0)
        .toList();
  }

  Widget _transactionHistory() {
    _historyTerms ??= _academicTerms();
    return FutureBuilder<List<FeeAcademicTermOption>>(
      future: _historyTerms,
      builder: (context, snapshot) => TransactionHistory(
        terms: snapshot.data ?? const [],
        hint: 'Item, payee, expense ID or receipt',
        sources: const {'ALL': 'All transactions', 'SCHOOL': 'School expenses', 'PETTY': 'Petty cash'},
        load: (page, query, term, dates, source) async {
          final data = _asMap(await _financeApi.get(
            '/api/schools/${widget.customSchoolId}/finance/transactions/history',
            query: {
              'page': '$page',
              'source': source,
              if (query.trim().isNotEmpty) 'query': query.trim(),
              if (term != null) 'academicTermId': '$term',
              if (dates != null) 'from': dates.start.toIso8601String().split('T').first,
              if (dates != null) 'to': dates.end.toIso8601String().split('T').first,
            },
          ));
          return (
            rows: _pageContent(data).map(_asMap).toList(),
            total: _asInt(data['totalElements']),
            pages: _asInt(data['totalPages']),
          );
        },
        buildRow: (row) => _historyRow(row, snapshot.data ?? const []),
      ),
    );
  }

  Widget _historyRow(Map<String, dynamic> row, List<FeeAcademicTermOption> terms) {
    final termId = _asInt(row['academicTermId']);
    final term = terms.where((t) => t.id == termId).firstOrNull;
    final type = _asText(row['transactionType']);
    final expense = type == 'EXPENSE' ? _expenseFromMap(row) : null;
    final date = _nullableDate(row['transactionDate']);
    final reference = displayPublicId(_asText(row['transactionCode']));
    final route = [_asText(row['sourcePocket']), _asText(row['destinationPocket'])]
        .where((value) => value.isNotEmpty).join(' → ');
    final fee = _asDouble(row['feeAmount']);
    return Wrap(
      spacing: 18, runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(width: 230, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_asText(row['description'], fallback: type.replaceAll('_', ' ')),
              style: Theme.of(context).textTheme.titleSmall),
          Text(reference),
          if (date != null) Text(_date(date)),
          Text(term?.label ?? 'Term $termId'),
        ])),
        SizedBox(width: 240, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(type.replaceAll('_', ' ')),
          if (route.isNotEmpty) Text(route.replaceAll('_', ' ')),
          if (_asText(row['vendor']).isNotEmpty) Text(_asText(row['vendor'])),
          if (expense != null)
            for (final item in expense.purchase.items) Text('${item.name} × ${item.quantity}'),
          if (_asText(row['receiptNumber']).isNotEmpty) Text(_asText(row['receiptNumber'])),
        ])),
        SizedBox(width: 190, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_money(_asDouble(row['actualAmount'])), style: const TextStyle(fontWeight: FontWeight.w700)),
          if (fee > 0) Text('Fee ${_money(fee)}'),
          Text(_asText(row['status']).replaceAll('_', ' ')),
          Text(_asText(row['createdBy'])),
        ])),
        if (expense != null && expense.hasReceiptAttachment)
          TextButton.icon(onPressed: () => _openExpenseReceipt(expense),
            icon: const Icon(Icons.receipt_long_outlined), label: const Text('View receipt')),
      ],
    );
  }

  Widget _buildSchoolExpensesTab() {
    return _buildExpenseRegister(
      title: 'School expenses',
      subtitle:
          'Payments made from school bank accounts, cheques, or the main school MoMo account.',
      source: _ExpenseSource.direct,
    );
  }

  Widget _buildExpenseRegister({
    required String title,
    String? subtitle,
    required _ExpenseSource? source,
    bool allowFinancialActions = true,
  }) {
    final records = _visibleExpensesFor(source);
    final filtered = _expenseQuery.trim().isNotEmpty || _expenseFilter != 'All';
    final emptyPettyCash =
        source == _ExpenseSource.pettyCash && records.isEmpty && !filtered;
    final schoolTotal = source == _ExpenseSource.direct
        ? _netSpend(records)
        : null;
    final requestedPage = _expensePageFor(source);
    final maxPage = records.isEmpty
        ? 0
        : (records.length - 1) ~/ _expensePageSize;
    final page = requestedPage > maxPage ? maxPage : requestedPage;
    final firstIndex = page * _expensePageSize;
    final lastIndex = (firstIndex + _expensePageSize) > records.length
        ? records.length
        : firstIndex + _expensePageSize;
    final pageRecords = records.sublist(firstIndex, lastIndex);
    final pageKey = switch (source) {
      _ExpenseSource.direct => 'school-expenses',
      _ExpenseSource.pettyCash => 'petty-cash-expenses',
      null => 'my-expenses',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (schoolTotal != null) ...[
          SizedBox(
            width: 280,
            child: Card(
              key: const ValueKey('school-expense-total'),
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      filtered
                          ? 'Filtered expense total'
                          : 'Total school expenses',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _money(schoolTotal),
                      style: const TextStyle(
                        color: AppColors.green,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      'Net spend · ${records.length} ${records.length == 1 ? 'expense' : 'expenses'}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        _SectionCard(
          title: title,
          subtitle: subtitle,
          child: Column(
            children: [
              if (!emptyPettyCash) ...[
                LayoutBuilder(
                  builder: (context, constraints) {
                    final search = TextField(
                      onChanged: (value) => setState(() {
                        _expenseQuery = value;
                        _resetExpensePages();
                      }),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search expenses',
                      ),
                    );
                    final filter = _Dropdown<String>(
                      width: 180,
                      value: _expenseFilter,
                      items: const ['All', 'Emergency', 'Refunded'],
                      onChanged: (value) => setState(() {
                        _expenseFilter = value;
                        _resetExpensePages();
                      }),
                    );
                    return constraints.maxWidth < 460
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              search,
                              const SizedBox(height: 8),
                              filter,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: search),
                              const SizedBox(width: 12),
                              filter,
                            ],
                          );
                  },
                ),
                const SizedBox(height: 16),
              ],
              _ExpenseTable(
                expenses: pageRecords,
                showSchoolTotals: source == _ExpenseSource.direct,
                requisitionReference: _requisitionReference,
                onRefund: _openRefundDialog,
                onReverse: _openExpenseReversalDialog,
                canReverse: _canRequestExpenseReversal,
                onView: _openExpenseDetailDialog,
                onPrint: _printExpenseRecord,
                onDownload: _downloadExpenseCopy,
                allowFinancialActions: allowFinancialActions,
                sortField: _expenseSortField,
                sortAscending: _expenseSortAscending,
                onSort: _sortExpenses,
              ),
              if (!emptyPettyCash) ...[
                const SizedBox(height: 14),
                _LedgerPagination(
                  keyPrefix: pageKey,
                  page: page,
                  totalItems: records.length,
                  pageSize: _expensePageSize,
                  onPrevious: page == 0
                      ? null
                      : () => _setExpensePage(source, page - 1),
                  onNext: page >= maxPage
                      ? null
                      : () => _setExpensePage(source, page + 1),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRequisitionsTab() {
    return _SectionCard(
      title: 'Requisitions',
      subtitle: _canViewAllFinance
          ? 'All spending requests in one place. Filter by funding source or status.'
          : 'Your spending requests and their current approval status.',
      trailing: FilledButton.icon(
        onPressed: _openCreateRequisitionDialog,
        icon: const Icon(Icons.add),
        label: const Text('New requisition'),
        style: _primaryButtonStyle(),
      ),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final fundingFilter = _Dropdown<String>(
                width: constraints.maxWidth < 720 ? constraints.maxWidth : 170,
                value: _requisitionFundingFilter,
                items: const ['All funding', 'School funds', 'Petty cash'],
                onChanged: (value) =>
                    setState(() => _requisitionFundingFilter = value),
              );
              final statusFilter = _Dropdown<String>(
                width: constraints.maxWidth < 720 ? constraints.maxWidth : 190,
                value: _requisitionFilter,
                items: [
                  'All',
                  ..._RequisitionStatus.values.map((status) => status.label),
                ],
                onChanged: (value) =>
                    setState(() => _requisitionFilter = value),
              );
              const guidance = Text(
                'Choose School funds or Petty cash when creating a request. The selected rules follow it through approval and payment.',
                style: TextStyle(color: _muted),
              );
              if (constraints.maxWidth < 720) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    guidance,
                    const SizedBox(height: 12),
                    fundingFilter,
                    const SizedBox(height: 10),
                    statusFilter,
                  ],
                );
              }
              return Row(
                children: [
                  const Expanded(child: guidance),
                  fundingFilter,
                  const SizedBox(width: 10),
                  statusFilter,
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          _RequisitionTable(
            requisitions: _visibleRequisitions,
            onOpen: (item) {
              if (item.status == _RequisitionStatus.draft &&
                  _isCurrentUser(item.requesterUserId)) {
                _openCreateRequisitionDialog(existing: item);
              } else {
                _openRequisitionWorkspace(item);
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPettyCashTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final section in _PettyCashSection.values)
              _TabPill(
                label: section.label,
                active: _pettyCashSection == section,
                badgeCount: switch (section) {
                  _PettyCashSection.workspace => _activeTopUpCount,
                  _PettyCashSection.reconciliations => _openReconciliationCount,
                },
                badgeMessage: switch (section) {
                  _PettyCashSection.workspace => _pendingItemLabel(
                    _activeTopUpCount,
                    'top-up request',
                    'top-up requests',
                  ),
                  _PettyCashSection.reconciliations => _pendingItemLabel(
                    _openReconciliationCount,
                    'reconciliation',
                    'reconciliations',
                  ),
                },
                onTap: () => setState(() => _pettyCashSection = section),
              ),
          ],
        ),
        const SizedBox(height: 16),
        switch (_pettyCashSection) {
          _PettyCashSection.workspace => _buildPettyCashWorkspace(),
          _PettyCashSection.reconciliations => _buildReconciliationsTab(),
        },
      ],
    );
  }

  Widget _buildPettyCashWorkspace() {
    final active = _float.status == _FloatStatus.active;
    final available = active ? _cashAvailable + _momoAvailable : 0.0;
    final reserved =
        (_float.cashReserved ?? _cashBalance - _cashAvailable) +
        (_float.momoReserved ?? _momoBalance - _momoAvailable);
    final needsTopUp =
        active &&
        _settings.floatThreshold > 0 &&
        _totalFloatBalance <= _settings.floatThreshold;

    final balance = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Available to spend',
          style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          _money(available),
          style: const TextStyle(
            color: AppColors.green,
            fontSize: 36,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 18,
          runSpacing: 4,
          children: [
            Text('Cash balance ${_money(_cashBalance)}'),
            Text('MoMo balance ${_money(_momoBalance)}'),
            if (reserved > 0) Text('Reserved ${_money(reserved)}'),
          ],
        ),
        if (!active || needsTopUp) ...[
          const SizedBox(height: 6),
          Text(
            active
                ? 'Top-up threshold reached'
                : 'Float status · ${_float.status.label}',
            style: const TextStyle(
              color: AppColors.amber,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );

    final manageFloat = MenuAnchor(
      menuChildren: [
        MenuItemButton(
          onPressed: _requestTopUp,
          child: const Text('Request top-up'),
        ),
        MenuItemButton(
          onPressed: _openPocketTransferDialog,
          child: const Text('Transfer between pockets'),
        ),
        MenuItemButton(
          onPressed: _openFloatDetails,
          child: const Text('Float details'),
        ),
        if (_canApproveFinance)
          MenuItemButton(
            onPressed: _openCycleSetupDialog,
            child: const Text('Settings'),
          ),
      ],
      builder: (context, controller, child) => OutlinedButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.expand_more_rounded),
        label: const Text('Manage float'),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
          child: LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth < 580
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      balance,
                      const SizedBox(height: 12),
                      manageFloat,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: balance),
                      const SizedBox(width: 16),
                      manageFloat,
                    ],
                  ),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => setState(
                () => _financeLedgerPage = _FinanceLedgerPage.topUps,
              ),
              child: Text(
                _activeTopUpCount > 0
                    ? 'Top-up history · ${_pendingItemLabel(_activeTopUpCount, 'request', 'requests')}'
                    : 'Top-up history',
              ),
            ),
            TextButton(
              onPressed: () => setState(
                () => _financeLedgerPage = _FinanceLedgerPage.transfers,
              ),
              child: const Text('Pocket transfer history'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _buildExpenseRegister(
          title: 'Petty cash expenses',
          source: _ExpenseSource.pettyCash,
        ),
      ],
    );
  }

  void _openFloatDetails() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => FinanceFormDialog(
        title: 'Float details',
        subtitle: 'Petty cash',
        primaryLabel: 'Close',
        showSecondaryAction: false,
        onPrimary: () => Navigator.pop(dialogContext),
        width: 480,
        child: Column(
          children: [
            _ReadOnlyRow('Status', _float.status.label),
            _ReadOnlyRow(
              'Approved float',
              _money(_settings.floatApprovedAmount),
            ),
            _ReadOnlyRow(
              'Single expense limit',
              _money(_settings.floatCeiling),
            ),
            _ReadOnlyRow('Top-up threshold', _money(_settings.floatThreshold)),
            _ReadOnlyRow(
              'Automatic approval',
              _settings.autoApprovePettyCash
                  ? 'Up to ${_money(_settings.autoApprovalLimit)}'
                  : 'Off',
            ),
            if (_settings.momoWalletNumber.isNotEmpty)
              _ReadOnlyRow('MoMo wallet', _settings.momoWalletNumber),
          ],
        ),
      ),
    );
  }

  Widget _buildFinancialFollowUpsTab() {
    final byFunding = _financialFollowUps.where(
      (item) =>
          _followUpFundingFilter == 'All sources' ||
          item.fundingLabel == _followUpFundingFilter,
    );
    final records =
        byFunding
            .where(
              (item) =>
                  _followUpStatusFilter == 'All statuses' ||
                  item.status.label == _followUpStatusFilter,
            )
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final open = byFunding
        .where((item) => item.status == _FollowUpStatus.open)
        .length;
    final awaitingEvidence = byFunding
        .where((item) => item.status == _FollowUpStatus.awaitingEvidence)
        .length;
    final recoveries = byFunding
        .where(
          (item) => item.type == _FollowUpType.staffRecovery && !item.isClosed,
        )
        .length;
    final overdue = byFunding.where((item) => item.isOverdue).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionCard(
          title: 'Follow-up summary',
          trailing: SizedBox(
            width: 240,
            child: DropdownButtonFormField<String>(
              key: const ValueKey('follow-up-funding'),
              value: _followUpFundingFilter,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Funding source'),
              items: [
                for (final source in [
                  'All sources',
                  ..._FundingSource.values.map((source) => source.label),
                  'Unconfirmed',
                ])
                  DropdownMenuItem(value: source, child: Text(source)),
              ],
              onChanged: (value) => setState(
                () => _followUpFundingFilter = value ?? 'All sources',
              ),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 720;
              final cardWidth = compact
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 36) / 4;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: cardWidth,
                    child: _ReconciliationMetric(
                      label: 'Open',
                      value: '$open',
                      icon: Icons.pending_actions_outlined,
                      color: AppColors.amber,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _ReconciliationMetric(
                      label: 'Awaiting evidence',
                      value: '$awaitingEvidence',
                      icon: Icons.attach_file_outlined,
                      color: AppColors.blue,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _ReconciliationMetric(
                      label: 'Staff recoveries',
                      value: '$recoveries',
                      icon: Icons.person_search_outlined,
                      color: AppColors.red,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _ReconciliationMetric(
                      label: 'Overdue',
                      value: '$overdue',
                      icon: Icons.event_busy_outlined,
                      color: AppColors.red,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Follow-up register',
          subtitle:
              'Open a record to review its linked transaction, append notes, and close it with an administrator resolution.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 260,
                child: DropdownButtonFormField<String>(
                  key: const ValueKey('follow-up-status'),
                  value: _followUpStatusFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items:
                      const [
                            'All statuses',
                            'Open',
                            'Awaiting evidence',
                            'Under investigation',
                            'Partially recovered',
                            'Closed',
                          ]
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(displayPublicIds(value)),
                            ),
                          )
                          .toList(),
                  onChanged: (value) => setState(
                    () => _followUpStatusFilter = value ?? 'All statuses',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (records.isEmpty)
                const _EmptyState(
                  icon: Icons.task_alt_outlined,
                  title: 'No financial follow-ups found',
                  subtitle: 'Try another funding source or status.',
                )
              else
                _TableShell(
                  columns: const [
                    'Reference',
                    'Type',
                    'Funding source',
                    'Related to',
                    'Owner',
                    'Amount',
                    'Due date',
                    'Status',
                  ],
                  rows: records
                      .map(
                        (item) => [
                          _MainCell(
                            key: ValueKey('follow-up-${item.reference}'),
                            title: item.reference,
                            subtitle: item.summary,
                            onTap: () => _openFollowUpDetailDialog(item),
                          ),
                          Text(item.type.label),
                          Text(item.fundingLabel),
                          Text(displayPublicIds(item.relatedReference)),
                          Text(item.owner),
                          Text(_money(item.amount)),
                          Text(
                            item.dueDate == null
                                ? 'No due date'
                                : _date(item.dueDate!),
                          ),
                          _StatusPill(
                            label: item.status.label,
                            color: item.status.color,
                          ),
                        ],
                      )
                      .toList(),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReconciliationsTab() {
    final records = _visibleReconciliations;
    final awaiting = _reconciliations
        .where((item) => item.status == _ReconciliationStatus.requested)
        .length;
    final inProgress = _reconciliations
        .where((item) => item.status == _ReconciliationStatus.inProgress)
        .length;
    final awaitingReview = _reconciliations
        .where((item) => item.status == _ReconciliationStatus.awaitingReview)
        .length;
    final varianceOpen = _reconciliations
        .where((item) => item.status == _ReconciliationStatus.varianceOpen)
        .length;
    final closed = _reconciliations
        .where(
          (item) =>
              item.status == _ReconciliationStatus.confirmed ||
              item.status == _ReconciliationStatus.varianceClosed,
        )
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_canViewAllFinance && widget.signOffClient != null)
          TermSignOffAction(
            key: ValueKey((lastCount: closed, cash: _cashBalance, momo: _momoBalance)),
            client: widget.signOffClient!,
            schoolId: widget.customSchoolId,
            area: SignOffArea.pettyCash,
          ),
        _SectionCard(
          title: 'Reconciliations',
          subtitle:
              'The custodian submits the count. The administrator who requested it confirms both balances.',
          trailing: !_canApproveFinance
              ? null
              : FilledButton.icon(
                  onPressed: _openReconciliationRequestDialog,
                  icon: const Icon(Icons.add_task_outlined),
                  label: const Text('Request reconciliation'),
                  style: _primaryButtonStyle(),
                ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 900;
              final cardWidth = compact
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 48) / 5;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: cardWidth,
                    child: _ReconciliationMetric(
                      label: 'Awaiting start',
                      value: '$awaiting',
                      icon: Icons.pending_actions_outlined,
                      color: AppColors.amber,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _ReconciliationMetric(
                      label: 'Count in progress',
                      value: '$inProgress',
                      icon: Icons.inventory_2_outlined,
                      color: AppColors.blue,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _ReconciliationMetric(
                      label: 'Awaiting confirmation',
                      value: '$awaitingReview',
                      icon: Icons.fact_check_outlined,
                      color: AppColors.amber,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _ReconciliationMetric(
                      label: 'Variance needs closure',
                      value: '$varianceOpen',
                      icon: Icons.warning_amber_rounded,
                      color: AppColors.red,
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _ReconciliationMetric(
                      label: 'Completed records',
                      value: '$closed',
                      icon: Icons.task_alt_outlined,
                      color: AppColors.green,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Reconciliation register',
          subtitle:
              'Filter records by status or request date. Newest requests appear first.',
          child: Column(
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 780;
                  final filterWidth = compact
                      ? constraints.maxWidth
                      : (constraints.maxWidth - 24) / 3;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: filterWidth,
                        child: DropdownButtonFormField<String>(
                          value: _reconciliationStatusFilter,
                          decoration: const InputDecoration(
                            labelText: 'Status',
                          ),
                          items:
                              const [
                                    'All statuses',
                                    'Requested',
                                    'In progress',
                                    'Confirmed',
                                    'Closed',
                                    'Variance needs review',
                                    'Variance closed',
                                  ]
                                  .map(
                                    (value) => DropdownMenuItem(
                                      value: value,
                                      child: Text(displayPublicIds(value)),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (value) => setState(
                            () => _reconciliationStatusFilter =
                                value ?? 'All statuses',
                          ),
                        ),
                      ),
                      SizedBox(
                        width: filterWidth,
                        child: _DateFilterButton(
                          label: 'From date',
                          date: _reconciliationFromDate,
                          onPressed: () => _pickReconciliationDate(from: true),
                        ),
                      ),
                      SizedBox(
                        width: filterWidth,
                        child: _DateFilterButton(
                          label: 'To date',
                          date: _reconciliationToDate,
                          onPressed: () => _pickReconciliationDate(from: false),
                        ),
                      ),
                    ],
                  );
                },
              ),
              if (_reconciliationFromDate != null ||
                  _reconciliationToDate != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() {
                      _reconciliationFromDate = null;
                      _reconciliationToDate = null;
                    }),
                    icon: const Icon(Icons.clear_rounded),
                    label: const Text('Clear date range'),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (records.isEmpty)
                const _EmptyState(
                  icon: Icons.fact_check_outlined,
                  title: 'No reconciliations found',
                  subtitle: 'Change the filters or request a reconciliation.',
                )
              else
                _TableShell(
                  columns: const [
                    'Reference',
                    'Requested',
                    'Expected',
                    'Counted',
                    'Variance',
                    'Status',
                    'Actions',
                  ],
                  rows: records
                      .map(
                        (item) => [
                          _MainCell(
                            title: item.reference,
                            subtitle: item.reason.isEmpty
                                ? 'No reason supplied'
                                : item.reason,
                            onTap: () => _openReconciliationDetail(item),
                          ),
                          Text(
                            '${_date(item.requestedAt)}\n${item.requestedBy}',
                          ),
                          Text(
                            item.hasSnapshot
                                ? _money(item.expectedTotal)
                                : 'Not started',
                          ),
                          Text(
                            item.status == _ReconciliationStatus.requested ||
                                    item.status ==
                                        _ReconciliationStatus.inProgress
                                ? 'Awaiting count'
                                : _money(item.actualTotal),
                          ),
                          _reconciliationVarianceCell(item),
                          _StatusPill(
                            label: item.statusLabel,
                            color: item.status.color,
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _openReconciliationDetail(item),
                            icon: const Icon(Icons.open_in_new_rounded),
                            label: const Text('Open'),
                          ),
                        ],
                      )
                      .toList(),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _reconciliationVarianceCell(_ReconciliationRecord item) {
    if (item.status == _ReconciliationStatus.requested ||
        item.status == _ReconciliationStatus.inProgress) {
      return const Text('Not counted', style: TextStyle(color: _muted));
    }
    final variance = item.totalVariance;
    final mismatch =
        variance == 0 &&
        (item.actualCash != item.expectedCash ||
            item.actualMomo != item.expectedMomo);
    return Text(
      mismatch
          ? 'Pocket balances differ'
          : variance == 0
          ? 'Matched'
          : '${variance > 0 ? 'Over' : 'Short'} ${_money(variance.abs())}',
      style: TextStyle(
        color: variance == 0 && !mismatch ? AppColors.green : AppColors.red,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  void _openReconciliationDetail(_ReconciliationRecord item) {
    setState(() {
      _selectedReconciliation = item;
      _financeLedgerPage = _FinanceLedgerPage.reconciliationDetail;
    });
  }

  Widget _financeRecordCard({
    required String title,
    required String subtitle,
    required List<Widget> actions,
    required List<Widget> summary,
    required List<Widget> details,
  }) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 820),
    child: _SectionCard(
      title: title,
      subtitle: subtitle,
      trailing: actions.isEmpty
          ? null
          : Wrap(spacing: 8, runSpacing: 8, children: actions),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...summary,
          if (details.isNotEmpty) ...[
            const SizedBox(height: 16),
            ExpansionTile(
              title: const Text('More details'),
              tilePadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              shape: const Border(top: BorderSide(color: _border)),
              collapsedShape: const Border(top: BorderSide(color: _border)),
              children: details,
            ),
          ],
        ],
      ),
    ),
  );

  Widget _recordAmount(String label, Widget value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: _muted)),
      const SizedBox(height: 4),
      DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
        child: value,
      ),
    ],
  );

  Widget _buildReconciliationDetailPage(_ReconciliationRecord item) {
    final requested = item.status == _ReconciliationStatus.requested;
    final counting = item.status == _ReconciliationStatus.inProgress;
    final counted = !requested && !counting;
    final isCustodian = _isCurrentUser(item.assignedToUserId);
    final awaitingReview = item.status == _ReconciliationStatus.awaitingReview;
    final linkedFollowUp = _financialFollowUps
        .where((followUp) => followUp.relatedReference == item.reference)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLedgerBackButton(
          'Back to reconciliations',
          onPressed: () => setState(() {
            _selectedReconciliation = null;
            _financeLedgerPage = null;
            _tab = _ExpenseTab.pettyCash;
            _pettyCashSection = _PettyCashSection.reconciliations;
          }),
        ),
        const SizedBox(height: 12),
        _financeRecordCard(
          title: displayPublicIds('Reconciliation ${item.reference}'),
          subtitle: requested
              ? 'Requested by ${item.requestedBy} · ${_date(item.requestedAt)}'
              : '${item.statusLabel} · ${item.assignedTo}',
          actions: [
            if (requested && isCustodian)
              FilledButton(
                onPressed: _startingReconciliation
                    ? null
                    : () => _startReconciliation(item),
                style: _primaryButtonStyle(),
                child: Text(
                  _startingReconciliation ? 'Starting…' : 'Start count',
                ),
              ),
            if (counting && isCustodian)
              FilledButton(
                onPressed: () => _openReconciliationConfirmationDialog(item),
                style: _primaryButtonStyle(),
                child: const Text('Confirm balances'),
              ),
            if (_isAssignedReview(item))
              FilledButton(
                onPressed: () => _reviewReconciliation(item),
                style: _primaryButtonStyle(),
                child: const Text('Confirm count'),
              ),
            if (_canApproveFinance &&
                item.status == _ReconciliationStatus.varianceOpen)
              FilledButton(
                onPressed: () => _openVarianceClosureDialog(item),
                style: _primaryButtonStyle(),
                child: const Text('Close variance'),
              ),
            if (linkedFollowUp != null)
              OutlinedButton(
                onPressed: () => _openFollowUpDetailDialog(linkedFollowUp),
                child: Text(displayPublicIds('Open ${linkedFollowUp.reference}')),
              ),
          ],
          summary: [
            if (!isCustodian && !counted) ...[
              Text(
                item.assignedToUserId == null
                    ? 'A custodian must be assigned before counting.'
                    : requested
                    ? 'Waiting for ${item.assignedTo} to start the count.'
                    : 'Waiting for ${item.assignedTo} to confirm the balances.',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
            ],
            if (requested) ...[
              if (isCustodian) ...[
                const Text('Assigned to', style: TextStyle(color: _muted)),
                Text(
                  item.assignedTo,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
              if (item.reason.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('Reason', style: TextStyle(color: _muted)),
                Text(item.reason),
              ],
            ] else ...[
              Wrap(
                spacing: 36,
                runSpacing: 12,
                children: [
                  if (item.hasSnapshot)
                    _recordAmount(
                      'Expected total',
                      Text(_money(item.expectedTotal)),
                    ),
                  if (counted) ...[
                    _recordAmount(
                      'Counted total',
                      Text(_money(item.actualTotal)),
                    ),
                    _recordAmount(
                      'Variance',
                      _reconciliationVarianceCell(item),
                    ),
                  ],
                ],
              ),
              if (awaitingReview) ...[
                const SizedBox(height: 14),
                if (item.actualCash != null)
                  _ReadOnlyRow('Cash counted', _money(item.actualCash!)),
                if (item.actualMomo != null)
                  _ReadOnlyRow('MoMo counted', _money(item.actualMomo!)),
                if (!_isAssignedReview(item))
                  Text('Waiting for ${item.requestedBy} to confirm the count.'),
              ],
              if (item.varianceResolution.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_reconciliationResolutionLabel(item.varianceResolution)),
              ] else if (item.status == _ReconciliationStatus.varianceClosed) ...[
                const SizedBox(height: 12),
                const Text('Reconciliation closed'),
              ],
            ],
          ],
          details: [
            if (!requested) ...[
              if (item.reason.trim().isNotEmpty)
                _ReadOnlyRow('Request reason', item.reason),
              if (item.hasSnapshot)
                _ReadOnlyRow(
                  'Expected balances',
                  'Cash ${_money(item.expectedCash!)} · MoMo ${_money(item.expectedMomo!)}',
                ),
              if (counted && item.actualCash != null && item.actualMomo != null)
                _ReadOnlyRow(
                  'Counted balances',
                  'Cash ${_money(item.actualCash!)} · MoMo ${_money(item.actualMomo!)}',
                ),
              if (item.evidenceReference.trim().isNotEmpty)
                _ReadOnlyRow('Evidence reference', item.evidenceReference),
              if (item.notes.trim().isNotEmpty)
                _ReadOnlyRow('Confirmation notes', item.notes),
              const Divider(),
              const Text(
                'Timeline',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              _ReadOnlyRow(
                'Requested',
                '${item.requestedBy} · ${_date(item.requestedAt)}',
              ),
              if (item.startedAt != null)
                _ReadOnlyRow(
                  'Count started',
                  '${item.startedBy ?? item.assignedTo} · ${_date(item.startedAt!)}',
                ),
              if (item.confirmedAt != null)
                _ReadOnlyRow(
                  'Custodian confirmed',
                  '${item.confirmedBy ?? item.assignedTo} · ${_date(item.confirmedAt!)}',
                ),
              if (item.reviewedAt != null)
                _ReadOnlyRow(
                  'Administrator confirmed',
                  '${item.reviewedBy ?? item.requestedBy} · ${_date(item.reviewedAt!)}',
                ),
              if (item.varianceResolvedAt != null)
                _ReadOnlyRow(
                  item.varianceResolution.isEmpty ? 'Closed by' : 'Variance resolved',
                  '${item.varianceResolvedBy ?? 'Administrator'} · ${_date(item.varianceResolvedAt!)}',
                ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildTopUpLedgerPage() {
    final topUps = _visibleTopUps;
    final maxPage = topUps.isEmpty ? 0 : (topUps.length - 1) ~/ _ledgerPageSize;
    final page = _topUpPage.clamp(0, maxPage);
    final pageItems = topUps
        .skip(page * _ledgerPageSize)
        .take(_ledgerPageSize)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLedgerBackButton('Back to petty cash'),
        const SizedBox(height: 10),
        _SectionCard(
          title: 'Top-up history',
          subtitle:
              'Every replenishment request and its approval, disbursement, or confirmation record.',
          trailing: FilledButton.icon(
            onPressed: _requestTopUp,
            icon: const Icon(Icons.add_card_outlined),
            label: const Text('Request top-up'),
            style: _primaryButtonStyle(),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      onChanged: (value) => setState(() {
                        _topUpQuery = value;
                        _topUpPage = 0;
                      }),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search request ID or approval code',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _Dropdown<String>(
                    width: 220,
                    value: _topUpFilter,
                    items: const [
                      'All',
                      'Pending',
                      'Queried',
                      'Approved',
                      'Disbursed',
                      'Confirmed',
                      'Confirmed with discrepancy',
                      'Declined',
                    ],
                    onChanged: (value) => setState(() {
                      _topUpFilter = value;
                      _topUpPage = 0;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (pageItems.isEmpty)
                const _EmptyState(
                  icon: Icons.add_card_outlined,
                  title: 'No top-up records found',
                  subtitle: 'Try another search or status filter.',
                )
              else
                _TableShell(
                  columns: const [
                    'Request',
                    'Requested',
                    'Approved',
                    'Status',
                    'Date',
                  ],
                  rows: pageItems
                      .map(
                        (item) => [
                          _MainCell(
                            title: item.requestId,
                            subtitle: '${item.expensesCount} expenses in cycle',
                            onTap: () => _openTopUpDetailPage(item),
                          ),
                          Text(_money(item.requestedAmount)),
                          Text(
                            item.approvedAmount == null
                                ? 'Not approved'
                                : _money(item.approvedAmount!),
                          ),
                          _StatusPill(
                            label: item.status.label,
                            color: item.status.color,
                          ),
                          Text(_date(item.confirmedAt ?? item.requestedAt)),
                        ],
                      )
                      .toList(),
                ),
              const SizedBox(height: 14),
              _LedgerPagination(
                page: page,
                totalItems: topUps.length,
                pageSize: _ledgerPageSize,
                onPrevious: page == 0
                    ? null
                    : () => setState(() => _topUpPage = page - 1),
                onNext: page >= maxPage
                    ? null
                    : () => setState(() => _topUpPage = page + 1),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTransferLedgerPage() {
    final transfers = _visibleTransfers;
    final maxPage = transfers.isEmpty
        ? 0
        : (transfers.length - 1) ~/ _ledgerPageSize;
    final page = _transferPage.clamp(0, maxPage);
    final pageItems = transfers
        .skip(page * _ledgerPageSize)
        .take(_ledgerPageSize)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLedgerBackButton('Back to petty cash'),
        const SizedBox(height: 10),
        _SectionCard(
          title: 'Pocket transfer history',
          subtitle:
              'Cash and MoMo movements are recorded independently from expenses for clean reconciliation.',
          trailing: FilledButton.icon(
            onPressed: _openPocketTransferDialog,
            icon: const Icon(Icons.swap_horiz),
            label: const Text('Transfer pocket'),
            style: _primaryButtonStyle(),
          ),
          child: Column(
            children: [
              TextField(
                onChanged: (value) => setState(() {
                  _transferQuery = value;
                  _transferPage = 0;
                }),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search transfer ID, pocket, or reference',
                ),
              ),
              const SizedBox(height: 18),
              if (pageItems.isEmpty)
                const _EmptyState(
                  icon: Icons.swap_horiz,
                  title: 'No pocket transfers found',
                  subtitle: 'Try another search term.',
                )
              else
                _TableShell(
                  columns: const [
                    'Transfer',
                    'Amount',
                    'Fee',
                    'Reference',
                    'Date',
                    'Actions',
                  ],
                  rows: pageItems
                      .map(
                        (item) => [
                          _MainCell(
                            title: '${item.fromPocket} to ${item.toPocket}',
                            subtitle: item.id,
                            onTap: () => _openTransferDetailDialog(item),
                          ),
                          Text(_money(item.amount)),
                          Text(_money(item.fee)),
                          Text(displayPublicIds(item.reference)),
                          Text(_date(item.date)),
                          PopupMenuButton<_TransferAction>(
                            tooltip: 'Transfer actions',
                            onSelected: (action) {
                              switch (action) {
                                case _TransferAction.view:
                                  _openTransferDetailDialog(item);
                                case _TransferAction.print:
                                  _snack(
                                    'Print copy for ${item.id} is ready to connect to the receipt service.',
                                  );
                                case _TransferAction.download:
                                  _snack(
                                    'Download copy for ${item.id} is ready to connect to the document service.',
                                  );
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: _TransferAction.view,
                                child: ListTile(
                                  leading: Icon(Icons.visibility_outlined),
                                  title: Text('View transfer'),
                                ),
                              ),
                              PopupMenuItem(
                                value: _TransferAction.print,
                                child: ListTile(
                                  leading: Icon(Icons.print_outlined),
                                  title: Text('Print copy'),
                                ),
                              ),
                              PopupMenuItem(
                                value: _TransferAction.download,
                                child: ListTile(
                                  leading: Icon(Icons.download_outlined),
                                  title: Text('Download copy'),
                                ),
                              ),
                            ],
                            icon: const Icon(Icons.more_horiz),
                          ),
                        ],
                      )
                      .toList(),
                ),
              const SizedBox(height: 14),
              _LedgerPagination(
                page: page,
                totalItems: transfers.length,
                pageSize: _ledgerPageSize,
                onPrevious: page == 0
                    ? null
                    : () => setState(() => _transferPage = page - 1),
                onNext: page >= maxPage
                    ? null
                    : () => setState(() => _transferPage = page + 1),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildApprovalsTab() {
    final advanceTasks = _requisitions.where(
      (item) => _advanceTask(item) != null,
    );
    final pendingRequisitions = _requisitions.where(
      (item) =>
          item.status == _RequisitionStatus.pending &&
          _isAssignedRequisitionApprover(item),
    );
    final pendingTopUps = _topUps.where(
      (item) =>
          item.status == _TopUpStatus.pending &&
          _isCurrentUser(item.approverUserId),
    );
    final pendingDisbursements = _topUps.where(
      (item) =>
          item.status == _TopUpStatus.approved &&
          _isCurrentUser(item.disburserUserId),
    );
    final pendingCorrections = _topUps.where(
      (item) =>
          item.status == _TopUpStatus.disputed &&
          _isCurrentUser(item.disburserUserId),
    );
    final pendingConfirmations = _topUps.where(
      (item) =>
          (item.status == _TopUpStatus.disbursed ||
              item.status == _TopUpStatus.corrected) &&
          _isCurrentUser(item.requesterUserId),
    );
    final pendingExpenseReversals = _expenseReversals.where(
      (item) =>
          item.status == _ExpenseReversalStatus.pending &&
          _isCurrentUser(item.approverUserId),
    );
    final hasAssignedTopUpAction =
        pendingTopUps.isNotEmpty ||
        pendingDisbursements.isNotEmpty ||
        pendingCorrections.isNotEmpty ||
        pendingConfirmations.isNotEmpty ||
        pendingExpenseReversals.isNotEmpty;
    if (!_canApproveFinance &&
        pendingRequisitions.isEmpty &&
        advanceTasks.isEmpty &&
        !hasAssignedTopUpAction) {
      return const _SectionCard(
        title: 'Action queue',
        subtitle: 'Finance actions appear here when they are assigned to you.',
        child: _InlineNotice(
          icon: Icons.lock_outline,
          color: AppColors.amber,
          text:
              'There is no finance approval, disbursement, or receipt confirmation assigned to you.',
        ),
      );
    }
    final pendingRatifications = _canApproveFinance
        ? _expenses.where(
            (item) =>
                item.approvalStatus ==
                _ExpenseApprovalStatus.pendingRatification,
          )
        : const <_ExpenseRecord>[];
    final pendingVarianceReviews = _canApproveFinance
        ? _expenses.where(
            (item) => item.varianceStatus == _VarianceStatus.pendingReview,
          )
        : const <_ExpenseRecord>[];
    final requisitionHistory =
        _requisitions
            .where(
              (item) =>
                  item.approvedAmount != null ||
                  item.status == _RequisitionStatus.rejected,
            )
            .toList()
          ..sort((a, b) => b.decisionDate.compareTo(a.decisionDate));
    final topUpHistory =
        _topUps
            .where(
              (item) =>
                  item.approvedAmount != null ||
                  item.status == _TopUpStatus.declined,
            )
            .toList()
          ..sort((a, b) => b.decisionDate.compareTo(a.decisionDate));
    final reversalHistory =
        _expenseReversals
            .where((item) => item.status != _ExpenseReversalStatus.pending)
            .toList()
          ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));

    return Column(
      children: [
        _SectionCard(
          title: 'Action queue',
          subtitle:
              'Only work assigned to you appears here: approvals, disbursements, receipt confirmations, and finance reviews.',
          child: Column(
            children: [
              for (final item in pendingRequisitions)
                _ActionTile(
                  icon: Icons.assignment_outlined,
                  iconColor: AppColors.amber,
                  title: '${item.title} · ${_money(item.requestedAmount)}',
                  subtitle:
                      'Requested by ${item.requestedBy} for ${item.category}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () => _rejectRequisition(item),
                        child: const Text('Reject'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () => _approveRequisition(item),
                        style: _primaryButtonStyle(),
                        child: Text(
                          item.isSchoolFundsAdvance
                              ? 'Review advance'
                              : 'Approve',
                        ),
                      ),
                    ],
                  ),
                ),
              for (final item in advanceTasks)
                _ActionTile(
                  icon: Icons.payments_outlined,
                  iconColor: item.status.color,
                  title: item.title,
                  subtitle: [
                    item.id,
                    item.status.label,
                    if (item.advanceChangeAmount != null)
                      _money(item.advanceChangeAmount!),
                  ].join(' · '),
                  trailing: FilledButton(
                    onPressed: () =>
                        _openAdvanceAction(item, _advanceTask(item)!),
                    child: Text(_advanceTask(item)!.label),
                  ),
                ),
              for (final item in pendingTopUps)
                _ActionTile(
                  icon: Icons.add_card_outlined,
                  iconColor: AppColors.blue,
                  title: item.requestId,
                  titleStyle: const TextStyle(
                    color: AppColors.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .2,
                  ),
                  subtitle:
                      'Top-up request · Requested by ${item.requester} on ${_date(item.requestedAt)}',
                  trailing: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _money(item.requestedAmount),
                        style: const TextStyle(
                          color: AppColors.text,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        key: ValueKey('review-top-up-${item.serverId}'),
                        onPressed: () =>
                            _openTopUpDetailPage(item, fromApprovals: true),
                        style: _primaryButtonStyle(),
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: const Text('Review request'),
                      ),
                    ],
                  ),
                  onTap: () => _openTopUpDetailPage(item, fromApprovals: true),
                ),
              for (final item in pendingDisbursements)
                _ActionTile(
                  icon: Icons.payments_outlined,
                  iconColor: AppColors.purple,
                  title: 'Disburse ${item.requestId}',
                  subtitle:
                      '${_money(item.approvedAmount ?? item.requestedAmount)} approved · receiver ${item.receiver ?? item.requester}',
                  trailing: FilledButton(
                    onPressed: () => _openDisburseTopUpDialog(item),
                    style: _primaryButtonStyle(),
                    child: const Text('Disburse'),
                  ),
                ),
              for (final item in pendingCorrections)
                _ActionTile(
                  icon: Icons.build_circle_outlined,
                  iconColor: AppColors.red,
                  title: 'Resolve ${item.requestId}',
                  subtitle:
                      'The recipient reported a problem with this disbursement.',
                  trailing: FilledButton(
                    onPressed: () =>
                        _openDisburseTopUpDialog(item, correction: true),
                    style: _primaryButtonStyle(),
                    child: const Text('Record correction'),
                  ),
                ),
              for (final item in pendingConfirmations)
                _ActionTile(
                  icon: Icons.how_to_reg_outlined,
                  iconColor: AppColors.amber,
                  title: 'Confirm funds for ${item.requestId}',
                  subtitle:
                      '${_money((item.cashAmount ?? 0) + (item.momoAmount ?? 0))} recorded by ${item.disburser ?? 'the disburser'}',
                  trailing: FilledButton(
                    onPressed: () => _openConfirmTopUpDialog(item),
                    style: _primaryButtonStyle(),
                    child: const Text('Confirm received'),
                  ),
                ),
              for (final reversal in pendingExpenseReversals)
                _ActionTile(
                  icon: Icons.cancel_presentation_outlined,
                  iconColor: AppColors.red,
                  title: 'Reverse expense · ${_money(reversal.amount)}',
                  subtitle:
                      '${reversal.reference} · ${reversal.reasonLabel} · requested by ${reversal.requester}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () =>
                            _decideExpenseReversal(reversal, 'decline'),
                        child: const Text('Decline'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: ValueKey(
                          'approve-expense-reversal-${reversal.serverId}',
                        ),
                        onPressed: () => _reviewExpenseReversal(reversal),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.red,
                        ),
                        child: const Text('Review reversal'),
                      ),
                    ],
                  ),
                ),
              for (final item in pendingRatifications)
                _ActionTile(
                  icon: Icons.gavel_outlined,
                  iconColor: AppColors.red,
                  title: '${item.description} requires ratification',
                  subtitle:
                      'Emergency expense · ${_money(item.amount)} recorded without prior approval',
                  trailing: FilledButton(
                    onPressed: () => _ratifyExpense(item),
                    style: _primaryButtonStyle(),
                    child: const Text('Ratify'),
                  ),
                ),
              for (final item in pendingVarianceReviews)
                _ActionTile(
                  icon: Icons.rule_folder_outlined,
                  iconColor: AppColors.amber,
                  title: '${item.description} requires variance review',
                  subtitle:
                      'Approved ${_money(item.approvedAmount ?? 0)} · actual ${_money(item.amount)} · ${item.varianceLabel}',
                  trailing: FilledButton(
                    onPressed: () => _openVarianceReviewDialog(item),
                    style: _primaryButtonStyle(),
                    child: const Text('Review variance'),
                  ),
                ),
              if (pendingRequisitions.isEmpty &&
                  advanceTasks.isEmpty &&
                  pendingTopUps.isEmpty &&
                  pendingDisbursements.isEmpty &&
                  pendingCorrections.isEmpty &&
                  pendingConfirmations.isEmpty &&
                  pendingExpenseReversals.isEmpty &&
                  pendingRatifications.isEmpty &&
                  pendingVarianceReviews.isEmpty)
                const _EmptyState(
                  icon: Icons.check_circle_outline,
                  title: 'No finance actions waiting',
                  subtitle:
                      'Approvals, disbursements, confirmations, and reviews are clear.',
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _SectionCard(
          title: 'Approval history',
          subtitle:
              'Completed finance decisions remain here for review and audit.',
          child:
              requisitionHistory.isEmpty &&
                  topUpHistory.isEmpty &&
                  reversalHistory.isEmpty
              ? const _EmptyState(
                  icon: Icons.history_outlined,
                  title: 'No approval history yet',
                  subtitle:
                      'Requisition, top-up, and expense-reversal decisions will appear here.',
                )
              : Column(
                  children: [
                    for (final item in requisitionHistory)
                      _ActionTile(
                        icon: Icons.assignment_turned_in_outlined,
                        iconColor: item.status.color,
                        title: '${item.id} · ${item.title}',
                        subtitle:
                            '${item.approvalDecisionLabel} by ${item.approver ?? 'Not recorded'} · ${_dateTime(item.decisionDate)} · ${_money(item.approvedAmount ?? item.requestedAmount)}',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _StatusPill(
                              label: item.status.label,
                              color: item.status.color,
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: _muted,
                            ),
                          ],
                        ),
                        onTap: () => _openRequisitionWorkspace(item),
                      ),
                    for (final item in topUpHistory)
                      _ActionTile(
                        icon: Icons.add_card_outlined,
                        iconColor: item.status.color,
                        title: '${item.requestId} · Petty-cash top-up',
                        subtitle:
                            '${item.approvalDecisionLabel} by ${item.approver ?? 'Not recorded'} · ${_dateTime(item.decisionDate)} · ${_money(item.approvedAmount ?? item.requestedAmount)}',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _StatusPill(
                              label: item.status.label,
                              color: item.status.color,
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: _muted,
                            ),
                          ],
                        ),
                        onTap: () => _openTopUpDetailPage(item),
                      ),
                    for (final reversal in reversalHistory)
                      _ActionTile(
                        icon: Icons.cancel_presentation_outlined,
                        iconColor: reversal.status.color,
                        title: '${reversal.reference} · Expense reversal',
                        subtitle:
                            '${reversal.status.label} · ${reversal.reasonLabel} · ${_money(reversal.amount)} · approver ${reversal.approver}',
                        trailing: _StatusPill(
                          label: reversal.status.label,
                          color: reversal.status.color,
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  _ReportPeriod get _currentReport => (
    termId: _academicTermId,
    closing: false,
    carriedForward: false,
    balance: _totalFloatBalance,
    expenses: _expenses,
    refunds: _refunds,
    reversals: _expenseReversals,
    requisitions: _requisitions,
    topUps: _topUps,
    transfers: _pocketTransfers,
    reconciliations: _reconciliations,
    followUps: _financialFollowUps
        .where(
          (item) => item.cycleId == null || item.cycleId == _settings.cycleId,
        )
        .toList(),
    openingBalances: _openingBalances,
  );

  Future<_ReportPeriod> _loadPastReport(FeeAcademicTermOption term) async {
    final query = {'academicTermId': '${term.id}'};
    final results = await Future.wait<dynamic>([
      _financeApi.get(
        '/api/schools/${widget.customSchoolId}/finance/cycles/${term.id}',
      ),
      _loadFinancePages('transactions', query),
      _loadFinancePages('requisitions', query),
      _loadFinancePages('reconciliations', query),
      _loadFinancePages('follow-ups', query),
    ]);
    final cycle = _asMap(results[0]);
    if (_asInt(cycle['academicTermId']) != term.id ||
        _asText(cycle['customSchoolId']) != widget.customSchoolId) {
      throw const FinanceApiException(
        'The selected term’s finance records are unavailable.',
      );
    }
    final transactions = _parseExpenseTransactions(results[1]);
    final cycleId = _asInt(cycle['id']);
    return (
      termId: term.id,
      closing: term.status == 'CLOSED',
      carriedForward: cycle['status'] == 'CARRIED_FORWARD',
      balance:
          _asDouble(cycle['cashBalance']) + _asDouble(cycle['momoBalance']),
      expenses: transactions.expenses,
      refunds: transactions.refunds,
      reversals: transactions.reversals,
      requisitions: _requisitionRecords(results[2]),
      topUps: _topUpRecords(
        _pageContent(
          results[1],
        ).where((item) => _asMap(item)['transactionType'] == 'TOP_UP').toList(),
      ),
      transfers: _transferRecords(results[1]),
      reconciliations: _reconciliationRecords(results[3]),
      followUps: _followUpRecords(
        results[4],
      ).where((item) => item.cycleId == cycleId).toList(),
      openingBalances: transactions.openingBalances,
    );
  }

  void _resetReportFilters() {
    _financeReportSearch.clear();
    _financeReportSource = 'All sources';
    _financeReportCategory = null;
    _financeReportStatus = 'All statuses';
    _financeReportPage = 0;
  }

  Widget _buildReportsTab() {
    _historyTerms ??= _academicTerms();
    return FutureBuilder<List<FeeAcademicTermOption>>(
      future: _historyTerms,
      builder: (context, snapshot) {
        final terms =
            (snapshot.data ?? const <FeeAcademicTermOption>[])
                .where((term) => !term.isPrepared && term.id != _academicTermId)
                .toList()
              ..sort((a, b) => b.id.compareTo(a.id));
        final current = snapshot.data
            ?.where((term) => term.id == _academicTermId)
            .firstOrNull;
        final selected = _reportTerm ?? current;
        final term = (
          label: selected?.label ?? 'Current academic term',
          dates: _termDates(selected?.startDate, selected?.endDate),
        );
        return _SectionCard(
          title: 'Finance reports',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 320,
                    child: DropdownButtonFormField<int>(
                      key: const ValueKey('finance-report-term'),
                      value: _reportTerm?.id ?? 0,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Academic term',
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 0,
                          child: Text(
                            current == null
                                ? 'Current academic term'
                                : '${current.label} (Current)',
                          ),
                        ),
                        for (final term in terms)
                          DropdownMenuItem(
                            value: term.id,
                            child: Text(term.label),
                          ),
                      ],
                      onChanged: _financeReportPdfBusy
                          ? null
                          : (id) {
                              if (id == null || id == (_reportTerm?.id ?? 0)) {
                                return;
                              }
                              setState(() {
                                _reportTerm = terms
                                    .where((term) => term.id == id)
                                    .firstOrNull;
                                _pastReport = _reportTerm == null
                                    ? null
                                    : _loadPastReport(_reportTerm!);
                                _resetReportFilters();
                              });
                            },
                    ),
                  ),
                  if (term.dates != null)
                    Text(
                      term.dates!,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                ],
              ),
              if (snapshot.hasError)
                TextButton(
                  onPressed: () =>
                      setState(() => _historyTerms = _academicTerms()),
                  child: const Text('Could not load academic terms. Retry'),
                ),
              const SizedBox(height: 12),
              if (_pastReport == null)
                _reportContent(_currentReport, term)
              else
                FutureBuilder<_ReportPeriod>(
                  key: ValueKey(_reportTerm!.id),
                  future: _pastReport,
                  builder: (context, past) {
                    if (past.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    if (past.hasError) {
                      return TextButton(
                        onPressed: () => setState(
                          () => _pastReport = _loadPastReport(_reportTerm!),
                        ),
                        child: const Text(
                          'Could not load this term’s finance records. Retry',
                        ),
                      );
                    }
                    return _reportContent(past.requireData, term);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _reportContent(_ReportPeriod period, _ReportTerm term) {
    final type = _financeReportType;
    final auditPack = type == _FinanceReportType.auditPack;
    final report = _financeReport(type, period);
    final visibleReport = _filterFinanceReport(
      report,
      search: _financeReportSearch.text,
      source: _financeReportSource,
      status: _financeReportStatus,
    );
    final sections = auditPack
        ? [
            for (final section in _FinanceReportType.values)
              if (section != _FinanceReportType.auditPack)
                _financeReport(section, period),
          ]
        : [visibleReport];
    final headers = auditPack
        ? const ['Report', 'Records', 'Key total']
        : visibleReport.headers;
    final rows = auditPack
        ? [
            for (final section in sections)
              [
                section.title,
                '${section.rows.length}',
                '${section.totalLabel} · ${_reportMoney(section.totalValue)}',
              ],
          ]
        : _financeReportDisplayRows(visibleReport);
    const pageSize = 8;
    final lastPage = rows.isEmpty ? 0 : (rows.length - 1) ~/ pageSize;
    final page = _financeReportPage.clamp(0, lastPage);
    final preview = rows.skip(page * pageSize).take(pageSize).toList();
    final filtering =
        _financeReportSearch.text.trim().isNotEmpty ||
        _financeReportCategory != null ||
        _financeReportSource != 'All sources' ||
        _financeReportStatus != 'All statuses';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 300,
              child: DropdownButtonFormField<_FinanceReportType>(
                key: const ValueKey('finance-report-type'),
                value: type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Report type'),
                items: [
                  for (final option in _FinanceReportType.values)
                    DropdownMenuItem(value: option, child: Text(option.label)),
                ],
                onChanged: (value) {
                  if (value == null || value == type) return;
                  setState(() {
                    _financeReportType = value;
                    _resetReportFilters();
                  });
                },
              ),
            ),
            FilledButton.icon(
              key: const ValueKey('finance-download-report-pdf'),
              onPressed: _financeReportPdfBusy
                  ? null
                  : () => _exportFinanceReportPdf(
                      type,
                      sections,
                      term,
                      forPrinting: false,
                    ),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(
                _financeReportPdfBusy
                    ? 'Preparing PDF…'
                    : 'Generate PDF report',
              ),
            ),
            OutlinedButton.icon(
              onPressed: () =>
                  _downloadFinanceReportCsv(type, sections, term),
              icon: const Icon(Icons.download_outlined),
              label: const Text('Download CSV'),
            ),
            OutlinedButton.icon(
              onPressed: _financeReportPdfBusy
                  ? null
                  : () => _exportFinanceReportPdf(
                      type,
                      sections,
                      term,
                      forPrinting: true,
                    ),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Print report'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (auditPack)
              Text('${sections.length} reports included')
            else if (!filtering || type == _FinanceReportType.items)
              Text(
                '${visibleReport.totalLabel} · ${_money(visibleReport.totalValue)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            Text(
              report.description,
              style: const TextStyle(color: AppColors.muted),
            ),
            if (type == _FinanceReportType.corrections && _reportTerm == null)
              TextButton(
                onPressed: _openRefundRegister,
                child: const Text('Open refund register'),
              ),
          ],
        ),
        if (!auditPack) ...[
          const SizedBox(height: 12),
          KeyedSubtree(
            key: ValueKey(type),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 300,
                  child: TextField(
                    key: const ValueKey('finance-report-search'),
                    controller: _financeReportSearch,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      labelText: 'Filter report',
                    ),
                    onChanged: (_) => setState(() {
                      _financeReportPage = 0;
                    }),
                  ),
                ),
                if (type == _FinanceReportType.items)
                  SizedBox(
                    width: 230,
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('finance-report-category'),
                      value: _financeReportCategory ?? '',
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All categories'),
                        ),
                        for (final category in {
                          ..._purchaseCategories,
                          for (final row in report.rows) row[3],
                          if (_financeReportCategory != null)
                            _financeReportCategory!,
                        })
                          DropdownMenuItem(
                            value: category,
                            child: Text(category),
                          ),
                      ],
                      onChanged: (value) => setState(() {
                        _financeReportCategory = _nullableText(value);
                        _financeReportPage = 0;
                      }),
                    ),
                  ),
                if (type == _FinanceReportType.expenses) ...[
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      value: _financeReportSource,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Funding source',
                      ),
                      items: [
                        for (final source in [
                          'All sources',
                          'School funds',
                          'Petty cash',
                        ])
                          DropdownMenuItem(value: source, child: Text(source)),
                      ],
                      onChanged: (value) => setState(() {
                        _financeReportSource = value ?? 'All sources';
                        _financeReportPage = 0;
                      }),
                    ),
                  ),
                  SizedBox(
                    width: 210,
                    child: DropdownButtonFormField<String>(
                      value: _financeReportStatus,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: [
                        for (final status in [
                          'All statuses',
                          ...period.expenses
                              .map((item) => item.status.label)
                              .toSet(),
                        ])
                          DropdownMenuItem(value: status, child: Text(status)),
                      ],
                      onChanged: (value) => setState(() {
                        _financeReportStatus = value ?? 'All statuses';
                        _financeReportPage = 0;
                      }),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (preview.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              filtering
                  ? 'No records match the current report filters.'
                  : 'No records for this academic term.',
              style: const TextStyle(color: AppColors.muted),
            ),
          )
        else ...[
          _FinanceReportTable(
            key: ValueKey('finance-report-table-$type'),
            headers: headers,
            rows: preview,
          ),
          if (!auditPack) ...[
            const SizedBox(height: 12),
            _LedgerPagination(
              keyPrefix: 'finance-report',
              page: page,
              totalItems: rows.length,
              pageSize: pageSize,
              onPrevious: page == 0
                  ? null
                  : () => setState(() => _financeReportPage = page - 1),
              onNext: page == lastPage
                  ? null
                  : () => setState(() => _financeReportPage = page + 1),
            ),
          ],
        ],
      ],
    );
  }

  _FinanceReportData _expenseRegisterReport(_ReportPeriod period) {
    final records = [...period.expenses]
      ..sort((a, b) => b.transactionDate.compareTo(a.transactionDate));
    return _FinanceReportData(
      type: _FinanceReportType.expenses,
      title: 'Expense register',
      description:
          'School funds and petty-cash expenses for the selected term.',
      headers: const [
        'Date',
        'Expense ID',
        'Source',
        'Description',
        'Payee',
        'Category',
        'Amount',
        'Fee',
        'Refunded',
        'Net spend',
        'Status',
        'Requisition',
        'Receipt',
      ],
      rows: records
          .map(
            (item) => [
              _date(item.transactionDate),
              item.expenseId,
              item.source.label,
              item.description,
              item.payee,
              item.purchase.items.isEmpty
                  ? item.category
                  : item.purchase.items
                        .map(
                          (line) => line.category.isEmpty
                              ? item.category
                              : line.category,
                        )
                        .toSet()
                        .join(' / '),
              _reportMoney(item.amount),
              _reportMoney(item.momoFee),
              _reportMoney(item.refundedAmount),
              _reportMoney(item.accountingAmount),
              item.status.label,
              _requisitionReference(item.requisitionId, period.requisitions) ??
                  'Not linked',
              item.purchase.receipts.isNotEmpty
                  ? item.purchase.receipts
                        .map((line) => line.receiptLabel)
                        .join(' / ')
                  : item.receiptSummary,
            ],
          )
          .toList(),
      totalLabel: 'Net recorded spend',
      totalValue: _netSpend(records),
    );
  }

  _FinanceReportData _purchaseItemsReport(_ReportPeriod period) {
    final records =
        period.expenses
            .where((expense) => expense.status != _ExpenseStatus.reversed)
            .toList()
          ..sort((a, b) => b.transactionDate.compareTo(a.transactionDate));
    final rows = <List<String>>[];
    final itemCents = <List<String>, int>{};
    for (final expense in records) {
      for (final item in expense.purchase.items) {
        final row = <String>[
          _date(expense.transactionDate),
          expense.expenseId,
          expense.source.label,
          item.category.isEmpty ? expense.category : item.category,
          item.name,
          item.quantity,
          _reportMoney(item.unitCents / 100),
          _reportMoney(item.cents / 100),
        ];
        rows.add(row);
        itemCents[row] = item.cents;
      }
    }
    return _FinanceReportData(
      type: _FinanceReportType.items,
      title: 'Purchase items',
      description:
          'Filter by category or item. Amounts are before refunds and fees. Reversed expenses are excluded.',
      headers: const [
        'Date',
        'Expense ID',
        'Source',
        'Category',
        'Item',
        'Qty',
        'Unit price',
        'Item total',
      ],
      rows: rows,
      totalLabel: 'Item total',
      totalValue: itemCents.values.fold(0, (sum, cents) => sum + cents) / 100,
      itemCents: itemCents,
    );
  }

  _FinanceReportData _pettyCashLedgerReport(_ReportPeriod period) {
    final lines = <_FinanceReportLine>[];
    for (final item in period.openingBalances) {
      final date = _asDate(item['transactionDate']);
      lines.add(
        _FinanceReportLine(
          date: date,
          cells: [
            _date(date),
            displayPublicId(_asText(item['transactionCode'])),
            'Opening balance',
            'Cash ${_reportMoney(_asDouble(item['cashAmount']))} / MoMo ${_reportMoney(_asDouble(item['momoAmount']))}',
            _reportMoney(_asDouble(item['actualAmount'])),
            _reportMoney(0),
            _reportMoney(0),
            'Brought forward',
          ],
        ),
      );
    }
    for (final item in period.topUps.where(
      (item) =>
          item.status == _TopUpStatus.confirmed ||
          item.status == _TopUpStatus.confirmedWithDiscrepancy,
    )) {
      final amount =
          item.actualReceived ??
          ((item.cashAmount ?? 0) + (item.momoAmount ?? 0));
      lines.add(
        _FinanceReportLine(
          date: item.confirmedAt ?? item.decisionDate,
          cells: [
            _date(item.confirmedAt ?? item.decisionDate),
            displayPublicId(item.requestId),
            'Confirmed top-up',
            'Cash ${_reportMoney(item.cashAmount ?? 0)} / MoMo ${_reportMoney(item.momoAmount ?? 0)}',
            _reportMoney(amount),
            _reportMoney(0),
            _reportMoney(0),
            item.status.label,
          ],
        ),
      );
    }
    for (final item in period.transfers) {
      lines.add(
        _FinanceReportLine(
          date: item.date,
          cells: [
            _date(item.date),
            displayPublicId(item.id),
            'Pocket transfer',
            '${item.fromPocket} to ${item.toPocket}',
            _reportMoney(item.amount),
            _reportMoney(item.amount),
            _reportMoney(item.fee),
            'Recorded',
          ],
        ),
      );
    }
    for (final item in period.expenses.where(
      (item) => item.source == _ExpenseSource.pettyCash,
    )) {
      lines.add(
        _FinanceReportLine(
          date: item.transactionDate,
          cells: [
            _date(item.transactionDate),
            displayPublicId(item.expenseId),
            'Expense',
            item.channel.label,
            _reportMoney(0),
            _reportMoney(item.amount),
            _reportMoney(item.momoFee),
            item.status.label,
          ],
        ),
      );
    }
    for (final reversal in period.reversals.where(
      (item) =>
          item.status == _ExpenseReversalStatus.approved &&
          (item.academicTermId == null || item.academicTermId == period.termId),
    )) {
      _ExpenseRecord? original;
      for (final expense in period.expenses) {
        if (expense.serverId == reversal.parentTransactionId) {
          original = expense;
          break;
        }
      }
      if (original?.source != _ExpenseSource.pettyCash) continue;
      final date = reversal.decidedAt ?? reversal.requestedAt;
      lines.add(
        _FinanceReportLine(
          date: date,
          cells: [
            _date(date),
            displayPublicId(reversal.reference),
            'Expense reversal',
            original!.channel.label,
            _reportMoney(reversal.amount),
            _reportMoney(0),
            _reportMoney(0),
            reversal.status.label,
          ],
        ),
      );
    }
    for (final item in period.reconciliations) {
      lines.add(
        _FinanceReportLine(
          date: item.reviewedAt ?? item.confirmedAt ?? item.requestedAt,
          cells: [
            _date(item.reviewedAt ?? item.confirmedAt ?? item.requestedAt),
            displayPublicId(item.reference),
            'Reconciliation',
            item.confirmedAt == null
                ? 'Cash and MoMo count'
                : 'Cash ${_reportMoney(item.actualCash ?? 0)} / MoMo ${_reportMoney(item.actualMomo ?? 0)}',
            item.totalVariance > 0
                ? _reportMoney(item.totalVariance)
                : _reportMoney(0),
            item.totalVariance < 0
                ? _reportMoney(item.totalVariance.abs())
                : _reportMoney(0),
            _reportMoney(0),
            item.statusLabel,
          ],
        ),
      );
    }
    lines.sort((a, b) => b.date.compareTo(a.date));
    return _FinanceReportData(
      type: _FinanceReportType.pettyCash,
      title: 'Petty cash ledger',
      description:
          'Movements and control checkpoints affecting the Cash and MoMo float.',
      headers: const [
        'Date',
        'Record',
        'Entry type',
        'Pocket / route',
        'Money in',
        'Money out',
        'Fee',
        'Status',
      ],
      rows: lines.map((line) => line.cells).toList(),
      totalLabel: period.carriedForward
          ? 'Closing balance (carried forward)'
          : period.closing
          ? 'Closing balance'
          : 'Current pocket balance',
      totalValue: period.balance,
    );
  }

  _FinanceReportData _controlsReport(_ReportPeriod period) {
    final lines = <_FinanceReportLine>[];
    for (final item in period.requisitions) {
      if (item.status == _RequisitionStatus.draft) continue;
      lines.add(
        _FinanceReportLine(
          date: item.decisionDate,
          cells: [
            _date(item.decisionDate),
            item.id,
            item.isEmergency ? 'Emergency request' : 'Requisition',
            item.requestedBy,
            _reportMoney(item.approvedAmount ?? item.requestedAmount),
            item.status.label,
            item.approver ?? 'Not assigned',
            item.notes,
          ],
        ),
      );
    }
    for (final item in period.topUps) {
      lines.add(
        _FinanceReportLine(
          date: item.decisionDate,
          cells: [
            _date(item.decisionDate),
            item.requestId,
            'Petty-cash top-up',
            item.requester,
            _reportMoney(item.approvedAmount ?? item.requestedAmount),
            item.status.label,
            item.approver ?? 'Not assigned',
            item.disburser == null
                ? 'No disburser selected'
                : 'Disburser: ${item.disburser}',
          ],
        ),
      );
    }
    for (final item in period.expenses.where(
      (item) =>
          item.isEmergency ||
          item.varianceStatus != _VarianceStatus.none ||
          (item.receiptNumber.isEmpty && item.purchase.receipts.isEmpty) ||
          item.reversal != null,
    )) {
      final isVariance = item.varianceStatus != _VarianceStatus.none;
      final controlType = item.reversal != null
          ? 'Expense reversal'
          : isVariance
          ? 'Expense variance'
          : item.isEmergency
          ? 'Emergency ratification'
          : 'Missing receipt';
      final controlStatus =
          item.reversal?.status.label ??
          (isVariance
              ? item.varianceStatus.label
              : item.isEmergency
              ? item.approvalStatus.label
              : 'Evidence required');
      final detail =
          item.reversal?.reasonLabel ??
          (isVariance
              ? item.varianceLabel
              : item.isEmergency
              ? item.notes
              : 'No receipt reference recorded');
      lines.add(
        _FinanceReportLine(
          date: item.transactionDate,
          cells: [
            _date(item.transactionDate),
            item.expenseId,
            controlType,
            item.payee,
            _reportMoney(item.amount),
            controlStatus,
            'Finance approver',
            detail,
          ],
        ),
      );
    }
    for (final item in period.followUps) {
      lines.add(
        _FinanceReportLine(
          date: item.createdAt,
          cells: [
            _date(item.createdAt),
            item.reference,
            item.type.label,
            item.owner,
            _reportMoney(item.amount),
            item.status.label,
            item.owner,
            item.summary,
          ],
        ),
      );
    }
    lines.sort((a, b) => b.date.compareTo(a.date));
    return _FinanceReportData(
      type: _FinanceReportType.controls,
      title: 'Approvals & exceptions',
      description:
          'Approval decisions and finance matters requiring or recording management attention.',
      headers: const [
        'Date',
        'Record',
        'Control type',
        'Requester / owner',
        'Amount',
        'Status',
        'Approver / responsible party',
        'Note',
      ],
      rows: lines.map((line) => line.cells).toList(),
      totalLabel: 'Open exception value',
      totalValue: period.followUps
          .where((item) => !item.isClosed)
          .fold<double>(0, (total, item) => total + item.amount),
    );
  }

  _FinanceReportData _correctionsReport(_ReportPeriod period) {
    final lines = <_FinanceReportLine>[];
    final termRefunds = period.refunds.where(
      (refund) =>
          refund.academicTermId == null ||
          refund.academicTermId == period.termId,
    );
    for (final item in termRefunds) {
      lines.add(
        _FinanceReportLine(
          date: item.receivedDate,
          cells: [
            _date(item.receivedDate),
            item.refundId,
            'Refund received',
            item.originalExpenseId,
            _reportMoney(item.amount),
            'Received',
            item.destination,
            '${item.paymentMethod}${item.reference.isEmpty ? '' : ' / ${item.reference}'}',
            item.reason,
          ],
        ),
      );
    }
    for (final item in period.reversals.where(
      (reversal) =>
          reversal.academicTermId == null ||
          reversal.academicTermId == period.termId,
    )) {
      lines.add(
        _FinanceReportLine(
          date: item.decidedAt ?? item.requestedAt,
          cells: [
            _date(item.decidedAt ?? item.requestedAt),
            item.reference,
            'Expense reversal',
            _expenseReferenceForServerId(
              item.parentTransactionId,
              period.expenses,
            ),
            _reportMoney(item.amount),
            item.status.label,
            item.approver,
            '—',
            '${item.reasonLabel}${item.notes.isEmpty ? '' : ' / ${item.notes}'}',
          ],
        ),
      );
    }
    lines.sort((a, b) => b.date.compareTo(a.date));
    return _FinanceReportData(
      type: _FinanceReportType.corrections,
      title: 'Refunds & reversals',
      description:
          'Refunds are received money; reversals are approval-controlled recording corrections.',
      headers: const [
        'Date',
        'Record',
        'Type',
        'Original expense',
        'Amount',
        'Status',
        'Destination / approver',
        'Payment / reference',
        'Reason',
      ],
      rows: lines.map((line) => line.cells).toList(),
      totalLabel: 'Refunds received',
      totalValue: termRefunds.fold<double>(
        0,
        (total, item) => total + item.amount,
      ),
    );
  }

  String _expenseReferenceForServerId(
    int serverId,
    List<_ExpenseRecord> expenses,
  ) {
    for (final item in expenses) {
      if (item.serverId == serverId) return item.expenseId;
    }
    return 'Expense #$serverId';
  }

  _FinanceReportData _financeReport(
    _FinanceReportType type,
    _ReportPeriod period,
  ) => switch (type) {
    _FinanceReportType.expenses => _expenseRegisterReport(period),
    _FinanceReportType.items => _purchaseItemsReport(period),
    _FinanceReportType.pettyCash => _pettyCashLedgerReport(period),
    _FinanceReportType.controls => _controlsReport(period),
    _FinanceReportType.corrections => _correctionsReport(period),
    _FinanceReportType.auditPack => _FinanceReportData.auditPack(),
  };

  _FinanceReportData _filterFinanceReport(
    _FinanceReportData report, {
    required String search,
    required String source,
    required String status,
  }) {
    if (report.type == _FinanceReportType.auditPack) return report;
    final query = search.trim().toLowerCase();
    final rows = report.rows.where((row) {
      if (query.isNotEmpty &&
          !row.any((cell) => publicIdMatches(cell, query))) {
        return false;
      }
      if (report.type == _FinanceReportType.items &&
          _financeReportCategory != null &&
          row[3] != _financeReportCategory) {
        return false;
      }
      if (report.type == _FinanceReportType.expenses) {
        if (source != 'All sources' && row[2] != source) return false;
        if (status != 'All statuses' && row[10] != status) return false;
      }
      return true;
    }).toList();
    return report.copyWithRows(rows);
  }

  Future<void> _downloadFinanceReportCsv(
    _FinanceReportType type,
    List<_FinanceReportData> reports,
    _ReportTerm term,
  ) async {
    final fileName = _financeReportFileName(type, 'csv');
    final contents = reports
        .map((report) => _financeReportCsv(report, term))
        .join('\r\n\r\n');
    try {
      final exporter = widget.financeCsvDownloader;
      final downloaded = exporter != null || kIsWeb
          ? await (exporter ?? exportFinanceCsv)(fileName, contents)
          : await picker.FilePicker.saveFile(
                  fileName: fileName,
                  type: picker.FileType.custom,
                  allowedExtensions: const ['csv'],
                  bytes: Uint8List.fromList(utf8.encode('\uFEFF$contents')),
                ) !=
                null;
      if (downloaded && mounted) _snack('${type.label} downloaded.');
    } catch (_) {
      if (mounted) _snack('The CSV report could not be downloaded.');
    }
  }

  Future<void> _exportFinanceReportPdf(
    _FinanceReportType type,
    List<_FinanceReportData> reports,
    _ReportTerm term, {
    required bool forPrinting,
  }) async {
    if (_financeReportPdfBusy) return;
    setState(() => _financeReportPdfBusy = true);
    try {
      final bytes = await buildFinanceAuditPackPdf(
        title: type == _FinanceReportType.auditPack
            ? 'Finance audit pack'
            : type.label,
        schoolId: widget.customSchoolId,
        termLabel: term.label,
        termDates: term.dates,
        generatedBy: (widget.recordedBy ?? '').trim().isEmpty
            ? 'Signed-in finance user'
            : widget.recordedBy!.trim(),
        generatedAt: DateTime.now(),
        sections: [
          for (final item in reports)
            FinanceAuditSection(
              title: item.title,
              total: '${item.totalLabel} · ${_reportMoney(item.totalValue)}',
              headers: item.headers,
              rows: _financeReportDisplayRows(item),
            ),
        ],
      );
      if (!mounted) return;
      final fileName = _financeReportFileName(type, 'pdf');
      if (forPrinting) {
        await Printing.layoutPdf(name: fileName, onLayout: (_) => bytes);
      } else if (await _saveFinancePdf(fileName, bytes) && mounted) {
        _snack('${type.label} PDF downloaded.');
      }
    } catch (_) {
      if (mounted) {
        _snack(
          forPrinting
              ? 'The report could not be opened for printing.'
              : 'The PDF report could not be downloaded.',
        );
      }
    } finally {
      if (mounted) setState(() => _financeReportPdfBusy = false);
    }
  }

  Future<bool> _saveFinancePdf(String fileName, Uint8List bytes) async {
    final downloader = widget.financePdfDownloader;
    if (downloader != null || kIsWeb) {
      if (!await (downloader ?? downloadReportPdf)(fileName, bytes)) {
        throw StateError('Could not download PDF.');
      }
      return true;
    }
    return await picker.FilePicker.saveFile(
          fileName: fileName,
          type: picker.FileType.custom,
          allowedExtensions: const ['pdf'],
          bytes: bytes,
        ) !=
        null;
  }

  String _financeReportCsv(_FinanceReportData report, _ReportTerm term) {
    final metadata = [
      ['Report', report.title],
      ['School', widget.customSchoolId],
      ['Academic term', term.label],
      if (term.dates != null) ['Term dates', term.dates!],
      [report.totalLabel, _reportMoney(report.totalValue)],
      ['Generated by', widget.recordedBy ?? 'Signed-in finance user'],
      ['Generated at', DateTime.now().toIso8601String()],
      <String>[],
    ];
    return [
      ...metadata,
      report.headers,
      ...report.rows,
    ].map((row) => row.map(_financeCsvCell).join(',')).join('\r\n');
  }

  List<List<String>> _financeReportDisplayRows(_FinanceReportData report) {
    if (report.type != _FinanceReportType.expenses) return report.rows;
    const receiptColumn = 12;
    return report.rows.map((row) {
      final displayRow = List<String>.from(row);
      if (displayRow.length > receiptColumn) {
        displayRow[receiptColumn] = _compactReceiptReference(
          displayRow[receiptColumn],
        );
      }
      return displayRow;
    }).toList();
  }

  String _compactReceiptReference(String reference) {
    const visibleCharacters = 8;
    if (reference.length <= 12) return reference;
    return '...${reference.substring(reference.length - visibleCharacters)}';
  }

  String _financeCsvCell(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  String _financeReportFileName(_FinanceReportType type, String extension) {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final date = '${now.year}${two(now.month)}${two(now.day)}';
    final term = _reportTerm == null ? '' : 'term-${_reportTerm!.id}-';
    return '${type.fileStem}-${widget.customSchoolId}-$term$date.$extension';
  }

  String _reportMoney(double value) => 'GHS ${value.toStringAsFixed(2)}';

  Future<void> _openRefundRegister() async {
    setState(() {
      _financeLedgerPage = _FinanceLedgerPage.refunds;
      _isLoadingRefundRegister = true;
      _refundRegisterError = null;
    });
    await _loadRefundRegister();
  }

  Future<List<dynamic>> _loadFinanceTransactions({int? termId}) =>
      _loadFinancePages('transactions', {
        if (termId != null) ...{
          'academicTermId': '$termId',
          'includeSchoolExpenseHistory': 'true',
        },
      });

  Future<List<dynamic>> _loadFinancePages(
    String resource,
    Map<String, String> filters,
  ) async {
    const pageSize = 200;
    final records = <dynamic>[];
    var page = 0;
    var totalPages = 1;
    do {
      final response = await _financeApi.get(
        '/api/schools/${widget.customSchoolId}/finance/$resource',
        query: {...filters, 'page': '$page', 'size': '$pageSize'},
      );
      final pageItems = _pageContent(response);
      records.addAll(pageItems);
      final reportedPages = _asInt(_asMap(response)['totalPages']);
      totalPages = reportedPages > 0
          ? reportedPages
          : pageItems.length < pageSize
          ? page + 1
          : page + 2;
      page += 1;
    } while (page < totalPages);
    return records;
  }

  Future<void> _loadRefundRegister() async {
    try {
      final transactions = await _loadFinanceTransactions();
      if (!mounted) return;
      setState(() {
        final records = _parseExpenseTransactions(transactions);
        _refundExpenseHistory = records.expenses;
        _refunds = records.refunds;
        _isLoadingRefundRegister = false;
        _refundRegisterError = null;
      });
    } on FinanceApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingRefundRegister = false;
        _refundRegisterError = error.message;
      });
    }
  }

  Widget _buildRefundRegisterPage() {
    if (_isLoadingRefundRegister) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(48),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_refundRegisterError != null) {
      return _SectionCard(
        title: 'Refund register',
        child: Column(
          children: [
            _InlineNotice(
              icon: Icons.error_outline,
              color: AppColors.red,
              text: _refundRegisterError!,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _loadRefundRegister,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ),
      );
    }

    final now = DateTime.now();
    final termRefunds = _refunds.where(
      (item) => item.academicTermId == _academicTermId,
    );
    final monthRefunds = _refunds.where(
      (item) =>
          item.receivedDate.year == now.year &&
          item.receivedDate.month == now.month,
    );
    final visible = _visibleRefunds;
    final maxPage = visible.isEmpty
        ? 0
        : (visible.length - 1) ~/ _expensePageSize;
    final page = _refundPage > maxPage ? maxPage : _refundPage;
    final firstIndex = page * _expensePageSize;
    final lastIndex = (firstIndex + _expensePageSize) > visible.length
        ? visible.length
        : firstIndex + _expensePageSize;
    final pageRecords = visible.sublist(firstIndex, lastIndex);
    final expected = _expectedRefundFollowUps;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLedgerBackButton('Back to reports'),
        const SizedBox(height: 8),
        _SectionCard(
          title: 'Refund register',
          subtitle:
              'Only money actually received into School funds appears here. Every refund remains linked to its original expense.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth >= 840
                      ? (constraints.maxWidth - 24) / 3
                      : constraints.maxWidth >= 520
                      ? (constraints.maxWidth - 12) / 2
                      : constraints.maxWidth;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _CompactMetricCard(
                        width: width,
                        title: 'Received this term',
                        value: _money(_refundTotal(termRefunds)),
                        subtitle:
                            '${termRefunds.length} ${termRefunds.length == 1 ? 'refund' : 'refunds'}',
                      ),
                      _CompactMetricCard(
                        width: width,
                        title: 'Received this month',
                        value: _money(_refundTotal(monthRefunds)),
                        subtitle:
                            '${monthRefunds.length} ${monthRefunds.length == 1 ? 'refund' : 'refunds'}',
                      ),
                      _CompactMetricCard(
                        width: width,
                        title: 'Current results',
                        value: _money(_refundTotal(visible)),
                        subtitle:
                            '${visible.length} ${visible.length == 1 ? 'refund' : 'refunds'}',
                      ),
                    ],
                  );
                },
              ),
              if (expected.isNotEmpty) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () => setState(() {
                    _financeLedgerPage = null;
                    _tab = _ExpenseTab.followUps;
                    _followUpFundingFilter = 'All sources';
                    _followUpStatusFilter = 'Open';
                  }),
                  icon: const Icon(Icons.schedule_outlined),
                  label: Text(
                    '${expected.length} expected ${expected.length == 1 ? 'return' : 'returns'} under follow-up · ${_money(_expectedRefundAmount)}',
                  ),
                ),
              ],
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final search = TextField(
                    onChanged: (value) => setState(() {
                      _refundQuery = value;
                      _refundPage = 0;
                    }),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Search refund, expense, payee, or reference',
                    ),
                  );
                  final period = _Dropdown<String>(
                    width: constraints.maxWidth < 560
                        ? constraints.maxWidth
                        : 180,
                    value: _refundPeriodFilter,
                    items: const ['All dates', 'This term', 'This month'],
                    onChanged: (value) => setState(() {
                      _refundPeriodFilter = value;
                      _refundPage = 0;
                    }),
                  );
                  if (constraints.maxWidth < 560) {
                    return Column(
                      children: [search, const SizedBox(height: 10), period],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: search),
                      const SizedBox(width: 12),
                      period,
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              _RefundTable(
                refunds: pageRecords,
                onOpenExpense: _openRefundOriginalExpense,
              ),
              const SizedBox(height: 14),
              _LedgerPagination(
                keyPrefix: 'refund-register',
                page: page,
                totalItems: visible.length,
                pageSize: _expensePageSize,
                onPrevious: page == 0
                    ? null
                    : () => setState(() => _refundPage = page - 1),
                onNext: page >= maxPage
                    ? null
                    : () => setState(() => _refundPage = page + 1),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _openRefundOriginalExpense(_RefundRecord refund) {
    for (final expense in _refundExpenseHistory) {
      if (expense.serverId == refund.originalTransactionId) {
        _openExpenseDetailDialog(expense);
        return;
      }
    }
    _snack('The original expense could not be loaded.');
  }

  Widget _expenseListTile(_ExpenseRecord item) {
    final sourceLabel = switch (item.source) {
      _ExpenseSource.direct => 'School funds',
      _ExpenseSource.pettyCash =>
        item.channel == _PaymentChannel.floatMomo
            ? 'Petty cash · MoMo pocket'
            : 'Petty cash · Cash pocket',
    };
    return _ActionTile(
      icon: item.source == _ExpenseSource.pettyCash
          ? Icons.account_balance_wallet_outlined
          : Icons.account_balance_outlined,
      iconColor: item.source == _ExpenseSource.pettyCash
          ? _green
          : AppColors.blue,
      title: item.description,
      subtitle:
          '$sourceLabel · ${item.category} · ${item.payee} · ${_date(item.transactionDate)}',
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _money(item.accountingAmount),
            style: const TextStyle(fontWeight: FontWeight.w800, color: _text),
          ),
          const SizedBox(height: 4),
          _StatusPill(label: item.status.label, color: item.status.color),
        ],
      ),
      onTap: () => _openExpenseDetailDialog(item),
    );
  }

  String? _requisitionReference(String? value, [List<_RequisitionRecord>? records]) {
    if (value == null) return null;
    for (final requisition in records ?? _requisitions) {
      if (requisition.id == value ||
          requisition.serverId?.toString() == value) {
        return requisition.id;
      }
    }
    return value;
  }

  void _openTopUpDetailPage(_TopUpRequest item, {bool fromApprovals = false}) {
    if (fromApprovals) {
      unawaited(_openTopUpApprovalReviewDialog(item));
      return;
    }
    setState(() {
      _selectedTopUp = item;
      _financeLedgerPage = _FinanceLedgerPage.topUpDetail;
      _selectedTopUpEvents = [];
    });
    unawaited(_loadTopUpEvents(item));
  }

  Future<List<_TopUpEvent>> _fetchTopUpEvents(_TopUpRequest item) async {
    if (item.serverId == null) return const [];
    final response = await _financeApi.get(
      '/api/schools/${widget.customSchoolId}/finance/top-ups/${item.serverId}/events',
    );
    return (response is List ? response : _pageContent(response)).map((value) {
      final map = _asMap(value);
      return _TopUpEvent(
        type: _asText(map['eventType']),
        actor: _asText(map['actor']),
        note: _nullableText(map['note']),
        cash: _nullableDouble(map['cashAmount']),
        momo: _nullableDouble(map['momoAmount']),
        wallet: _nullableText(map['momoWalletNumber']),
        reference: _nullableText(map['reference']),
        at: _asDate(map['createdAt']),
      );
    }).toList();
  }

  Future<void> _loadTopUpEvents(_TopUpRequest item) async {
    try {
      final events = await _fetchTopUpEvents(item);
      if (mounted && _selectedTopUp?.serverId == item.serverId) {
        setState(() => _selectedTopUpEvents = events);
      }
    } catch (_) {}
  }

  Future<void> _openTopUpApprovalReviewDialog(_TopUpRequest item) async {
    if (!_canApproveFinance || widget.currentUserId != item.approverUserId) {
      await _showBlockingNotice(
        title: 'Assigned approver only',
        message:
            'This top-up can only be approved by ${item.approver ?? 'its assigned approver'}.',
        icon: Icons.lock_outline,
      );
      return;
    }
    if (item.serverId == null) {
      await _showBlockingNotice(
        title: 'Request unavailable',
        message:
            'This top-up request is missing its reference and cannot be approved.',
      );
      return;
    }
    if (_topUpDisbursers.isEmpty) {
      await _showBlockingNotice(
        title: 'Disburser required',
        message: 'No eligible disburser is available for this top-up request.',
      );
      return;
    }

    final currentFloat = _cashBalance + _momoBalance;
    final projectedFloat = currentFloat + item.requestedAmount;
    final events = _fetchTopUpEvents(item);
    final approvedFloat = _settings.floatApprovedAmount;
    final formKey = GlobalKey<FormState>();
    int? disburserId;
    var approvalNote = '';

    final decision = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => FinanceFormDialog(
          title: item.requestId,
          subtitle: 'Review this petty cash top-up before approval.',
          width: 600,
          primaryLabel: 'Approve request',
          persistentActions: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
              onPressed: () => Navigator.pop(dialogContext, 'decline'),
              child: const Text('Decline'),
            ),
          ],
          onPrimary: () {
            if (!(formKey.currentState?.validate() ?? false)) return;
            Navigator.pop(dialogContext, 'approve');
          },
          child: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DialogSummary(
                  title: 'Top-up requested',
                  value: _money(item.requestedAmount),
                  subtitle:
                      '${item.requester} · ${_date(item.requestedAt)} · ${item.expensesCount} ${item.expensesCount == 1 ? 'expense' : 'expenses'} in cycle',
                  color: AppColors.blue,
                ),
                const SizedBox(height: 14),
                _FormSection(
                  title: 'Request summary',
                  child: Column(
                    children: [
                      _ReadOnlyRow('Requester', item.requester),
                      _ReadOnlyRow('Current float', _money(currentFloat)),
                      _ReadOnlyRow(
                        'Float after top-up',
                        _money(projectedFloat),
                      ),
                      _ReadOnlyRow('Approved float', _money(approvedFloat)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F8FC),
                    border: Border.all(color: const Color(0xFFDCE5F2)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'REQUEST REASON',
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: .6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      FutureBuilder<List<_TopUpEvent>>(
                        future: events,
                        builder: (context, snapshot) {
                          final note = snapshot.data
                              ?.where(
                                (event) =>
                                    event.type.toUpperCase() == 'REQUESTED',
                              )
                              .map((event) => event.note?.trim())
                              .whereType<String>()
                              .where((note) => note.isNotEmpty)
                              .firstOrNull;
                          return Text(
                            snapshot.connectionState != ConnectionState.done
                                ? 'Loading request reason…'
                                : snapshot.hasError
                                ? 'Could not load the request reason.'
                                : note ?? 'No request reason was provided.',
                            style: const TextStyle(
                              color: AppColors.text,
                              fontWeight: FontWeight.w700,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                if (approvedFloat > 0 && projectedFloat > approvedFloat) ...[
                  const SizedBox(height: 14),
                  _InlineNotice(
                    icon: Icons.warning_amber_rounded,
                    color: AppColors.red,
                    text:
                        'This top-up would place the float ${_money(projectedFloat - approvedFloat)} above the approved amount.',
                  ),
                ],
                const SizedBox(height: 14),
                _FormSection(
                  title: 'Approval',
                  child: Column(
                    children: [
                      DropdownButtonFormField<int>(
                        isExpanded: true,
                        key: const ValueKey('top-up-approval-disburser'),
                        value: disburserId,
                        decoration: const InputDecoration(
                          labelText: 'Who will disburse the funds?',
                        ),
                        items: _topUpDisbursers
                            .map(
                              (actor) => DropdownMenuItem(
                                value: actor.id,
                                child: Text(
                                  '${actor.name} · ${displayRoleName(actor.role)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) => value == null
                            ? 'Select the person who will disburse the funds.'
                            : null,
                        onChanged: (value) =>
                            setDialogState(() => disburserId = value),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const ValueKey('top-up-approval-note'),
                        minLines: 2,
                        maxLines: 3,
                        onChanged: (value) => approvalNote = value,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Add an approval note.'
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Approval note',
                          hintText: 'State what was checked before approval.',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || decision == null) return;
    if (decision == 'decline') {
      await _declineTopUp(item);
      return;
    }

    await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/top-ups/${item.serverId}/approve',
        body: {'disburserUserId': disburserId, 'notes': approvalNote.trim()},
      ),
      successMessage: '${item.requestId} approved.',
    );
  }

  Widget _buildTopUpDetailPage(_TopUpRequest item) {
    final waitingFor = switch (item.status) {
      _TopUpStatus.pending => item.approver,
      _TopUpStatus.approved => item.disburser,
      _ => null,
    };
    final requestNote = _selectedTopUpEvents
        .where((event) => event.type.toUpperCase() == 'REQUESTED')
        .firstOrNull
        ?.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLedgerBackButton(
          'Back to top-up history',
          onPressed: () => setState(() {
            _selectedTopUp = null;
            _selectedTopUpEvents = [];
            _financeLedgerPage = _FinanceLedgerPage.topUps;
          }),
        ),
        const SizedBox(height: 12),
        _financeRecordCard(
          title: 'Top-up ${item.requestId}',
          subtitle: [
            item.status.label,
            item.requester,
            if (waitingFor != null && waitingFor.trim().isNotEmpty)
              'Waiting for $waitingFor',
          ].join(' · '),
          actions: _topUpActions(item),
          summary: [
            Wrap(
              spacing: 36,
              runSpacing: 12,
              children: [
                _recordAmount('Requested', Text(_money(item.requestedAmount))),
                if (item.approvedAmount != null)
                  _recordAmount('Approved', Text(_money(item.approvedAmount!))),
                if (item.actualReceived != null)
                  _recordAmount(
                    'Actual received',
                    Text(_money(item.actualReceived!)),
                  ),
              ],
            ),
            if (item.cashAmount != null || item.momoAmount != null) ...[
              const SizedBox(height: 10),
              Text(
                [
                  if (item.cashAmount != null)
                    'Cash ${_money(item.cashAmount!)}',
                  if (item.momoAmount != null)
                    'MoMo ${_money(item.momoAmount!)}',
                ].join(' · '),
              ),
            ],
            if (requestNote != null && requestNote.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(requestNote),
            ],
          ],
          details: [
            _ReadOnlyRow('Requested on', _date(item.requestedAt)),
            if (item.approver != null) _ReadOnlyRow('Approver', item.approver!),
            if (item.approvedAt != null)
              _ReadOnlyRow('Approved on', _date(item.approvedAt!)),
            if (item.disburser != null)
              _ReadOnlyRow('Disburser', item.disburser!),
            if (item.receiver != null) _ReadOnlyRow('Receiver', item.receiver!),
            if (item.momoWalletNumber != null)
              _ReadOnlyRow('MoMo wallet', item.momoWalletNumber!),
            if (item.confirmedAt != null)
              _ReadOnlyRow('Confirmed on', _date(item.confirmedAt!)),
            _ReadOnlyRow('Expenses in cycle', '${item.expensesCount}'),
            if (_selectedTopUpEvents.isNotEmpty) ...[
              const Divider(),
              const Text(
                'Approval & disbursement history',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final event in _selectedTopUpEvents)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(event.type.replaceAll('_', ' ')),
                  subtitle: Text(
                    [
                      event.actor,
                      _dateTime(event.at),
                      if (event.note != null) event.note!,
                      if (event.cash != null) 'Cash ${_money(event.cash!)}',
                      if (event.momo != null) 'MoMo ${_money(event.momo!)}',
                      if (event.wallet != null) event.wallet!,
                      if (event.reference != null) event.reference!,
                    ].join(' · '),
                  ),
                ),
            ],
            if (item.transactions.isNotEmpty) ...[
              const Divider(),
              const Text(
                'Cycle transactions',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final transaction in item.transactions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(transaction.description),
                  subtitle: Text(
                    '${transaction.transactionId} · ${transaction.category} · ${_date(transaction.date)}',
                  ),
                  trailing: Text(_money(transaction.amount)),
                ),
            ],
          ],
        ),
      ],
    );
  }

  List<Widget> _topUpActions(_TopUpRequest item) {
    final isRequester = widget.currentUserId == item.requesterUserId;
    final isApprover = widget.currentUserId == item.approverUserId;
    final isDisburser = widget.currentUserId == item.disburserUserId;
    final canManageDisburser = _canApproveFinance;
    switch (item.status) {
      case _TopUpStatus.pending:
        return [
          if (isRequester)
            OutlinedButton(
              onPressed: () => _topUpNoteAction(
                item,
                'cancel',
                'Cancel request',
                'Why is this request being cancelled?',
              ),
              child: const Text('Cancel request'),
            ),
          if (isApprover) ...[
            OutlinedButton(
              onPressed: () => _declineTopUp(item),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
              child: const Text('Decline'),
            ),
            FilledButton(
              onPressed: () => _approveTopUp(item),
              style: _primaryButtonStyle(),
              child: const Text('Approve'),
            ),
          ],
        ];
      case _TopUpStatus.approved:
        return [
          if (isApprover)
            OutlinedButton(
              onPressed: () => _topUpNoteAction(
                item,
                'revoke-approval',
                'Revoke approval',
                'Why is this approval being revoked?',
              ),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
              child: const Text('Revoke approval'),
            ),
          if (canManageDisburser)
            OutlinedButton(
              onPressed: () => _reassignTopUpDisburser(item),
              child: const Text('Reassign disburser'),
            ),
          if (isDisburser)
            FilledButton(
              onPressed: () => _openDisburseTopUpDialog(item),
              style: _primaryButtonStyle(),
              child: const Text('Disburse'),
            ),
        ];
      case _TopUpStatus.disbursed:
        return [
          if (isRequester)
            OutlinedButton(
              onPressed: () => _topUpNoteAction(
                item,
                'report-problem',
                'Report a problem',
                'Describe what was wrong with the cash, MoMo amount, or wallet.',
              ),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
              child: const Text('Report a problem'),
            ),
          if (isRequester)
            FilledButton(
              onPressed: () => _openConfirmTopUpDialog(item),
              style: _primaryButtonStyle(),
              child: const Text('Confirm received'),
            ),
        ];
      case _TopUpStatus.disputed:
        return [
          if (isRequester)
            FilledButton(
              onPressed: () => _openConfirmTopUpDialog(item),
              style: _primaryButtonStyle(),
              child: const Text('Confirm receipt now'),
            ),
          if (canManageDisburser)
            OutlinedButton(
              onPressed: () => _reassignTopUpDisburser(item),
              child: const Text('Reassign disburser'),
            ),
          if (isDisburser || canManageDisburser)
            FilledButton(
              onPressed: () => _openDisburseTopUpDialog(item, correction: true),
              style: _primaryButtonStyle(),
              child: const Text('Record correction'),
            ),
        ];
      case _TopUpStatus.corrected:
        return [
          if (isRequester)
            OutlinedButton(
              onPressed: () => _topUpNoteAction(
                item,
                'report-problem',
                'Report another problem',
                'Describe what is still incorrect.',
              ),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
              child: const Text('Report a problem'),
            ),
          if (isRequester)
            FilledButton(
              onPressed: () => _openConfirmTopUpDialog(item),
              style: _primaryButtonStyle(),
              child: const Text('Confirm corrected funds'),
            ),
        ];
      case _TopUpStatus.queried:
      case _TopUpStatus.declined:
      case _TopUpStatus.cancelled:
      case _TopUpStatus.approvalRevoked:
      case _TopUpStatus.confirmed:
      case _TopUpStatus.confirmedWithDiscrepancy:
        return [];
    }
  }

  void _openRecordExpenseDialog({_RequisitionRecord? requisition}) {
    if (requisition == null) {
      _snack('Create and approve a requisition before recording an expense.');
      return;
    }
    if (requisition.advanceToRequester &&
        requisition.status != _RequisitionStatus.awaitingSpend) {
      _snack(
        'The requester must confirm the exact advance received before recording spend.',
      );
      return;
    }
    final advance = requisition.advanceAmount;
    final approvedAmount =
        requisition.approvedAmount ??
        (requisition.isEmergency ? requisition.requestedAmount : null);
    if (approvedAmount == null) {
      _snack('Approve this requisition before recording actual spend.');
      return;
    }
    final payee = TextEditingController(
      text: requisition.payee == 'Not provided' ? '' : requisition.payee,
    );
    final receipt = TextEditingController();
    final estimate = requisition.purchase;
    final items = _purchaseLinesFor(requisition);
    final receipts = <_PurchaseLine>[];
    final changeReason = TextEditingController();
    var saving = false;
    final notes = TextEditingController();
    final momoCharge = TextEditingController();
    final availableChannels = requisition.fundingSource.allowedChannels;
    final reservedPocket = requisition.pettyCashPocket;
    _PaymentChannel channel =
        reservedPocket ??
        availableChannels.firstWhere(
          (value) => value.apiValue == requisition.advanceChannel,
          orElse: () => availableChannels.first,
        );
    double availableFor(_PaymentChannel pocket) {
      final (balance, unreserved, reserved) = switch (pocket) {
        _PaymentChannel.floatCash => (
          _cashBalance,
          _cashAvailable,
          _float.cashReserved,
        ),
        _PaymentChannel.floatMomo => (
          _momoBalance,
          _momoAvailable,
          _float.momoReserved,
        ),
        _ => (0.0, 0.0, null),
      };
      if (pocket != reservedPocket) return unreserved;
      final available = reserved == null ? unreserved : balance - reserved;
      return (available + approvedAmount).clamp(0.0, balance).toDouble();
    }

    String paymentLabel(_PaymentChannel method) {
      if (advance == null &&
          (method == _PaymentChannel.floatCash ||
              method == _PaymentChannel.floatMomo)) {
        return '${method.label} · ${_money(availableFor(method))} available';
      }
      return method.label;
    }

    var hasMomoCharge = false;
    picker.PlatformFile? receiptAttachment;
    final formKey = GlobalKey<FormState>();
    String? attachmentError;

    showDialog<void>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            void updatePurchase() => setDialogState(() {});

            final actualCents = _purchaseTotal(items);
            final amountValue = actualCents / 100;
            final variance = _SpendVariance(
              actualCents: actualCents,
              approvedCents: (approvedAmount * 100).round(),
              tolerance: _settings.varianceTolerancePercent,
              complete:
                  items.isNotEmpty && items.every((line) => line.cents > 0),
            );
            final purchase = _PurchaseDetails(items: items, receipts: receipts);
            final changed =
                purchase.changedFrom(estimate) ||
                (estimate.items.isEmpty &&
                    requisition.category != 'Uncategorised' &&
                    purchase.category != requisition.category) ||
                (requisition.payee != 'Not provided' &&
                    receipts.any(
                      (line) =>
                          line.name.trim().toLowerCase() !=
                          requisition.payee.toLowerCase(),
                    )) ||
                actualCents != (requisition.requestedAmount * 100).round();
            final receiptMismatch =
                receipts.isNotEmpty && _purchaseTotal(receipts) != actualCents;
            final momoChargeValue = channel.isMomo && hasMomoCharge
                ? _parseAmount(momoCharge.text)
                : 0.0;
            final selectedPocketBalance = availableFor(channel);
            final returnedChange = advance == null
                ? 0.0
                : double.parse(
                    (advance - amountValue - momoChargeValue).toStringAsFixed(
                      2,
                    ),
                  );

            String? validateSpend(double actual) {
              if (actual <= 0) {
                return 'Enter an amount greater than zero.';
              }
              if (advance != null) {
                if (returnedChange < 0) {
                  return 'Spend and charges cannot exceed the confirmed advance.';
                }
                return null;
              }
              if (requisition.fundingSource == _FundingSource.pettyCash &&
                  actual > _settings.floatCeiling) {
                return 'Maximum petty-cash spend is ${_money(_settings.floatCeiling)}.';
              }
              if (requisition.fundingSource == _FundingSource.pettyCash &&
                  actual + momoChargeValue > selectedPocketBalance) {
                return '${channel == _PaymentChannel.floatCash ? 'Cash' : 'MoMo'} has only ${_money(selectedPocketBalance)} available.';
              }
              return null;
            }

            return FinanceFormDialog(
              purchaseStyle: true,
              showSecondaryAction: MediaQuery.sizeOf(context).width >= 490,
              title: 'Record actual spend',
              subtitle: requisition.id,
              persistentActions: [
                _LiveSpendVariance(variance),
                _PurchaseTotal(amount: amountValue, label: 'Actual total'),
              ],
              primaryLabel: 'Record spend',
              onPrimary: () async {
                if (saving ||
                    !(formKey.currentState?.validate() ?? false) ||
                    receiptMismatch) {
                  return;
                }
                final actual = amountValue;
                final details = _PurchaseDetails(
                  items: items,
                  receipts: receipts,
                  reason: changed ? changeReason.text.trim() : '',
                );
                final charge = channel.isMomo && hasMomoCharge
                    ? _parseAmount(momoCharge.text)
                    : 0.0;
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (confirmationContext) => FinanceFormDialog(
                    title: 'Confirm actual spend',
                    subtitle:
                        'Affirm the final amount before the expense is recorded.',
                    primaryLabel: variance.hasDifference
                        ? 'Affirm and record'
                        : 'Confirm and record',
                    secondaryLabel: 'Back',
                    width: 560,
                    onPrimary: () => Navigator.pop(confirmationContext, true),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            requisition.title,
                            style: const TextStyle(
                              color: AppColors.text,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${channel.label}${channel.isMomo && charge > 0 ? ' · ${_money(charge)} charge' : ''}',
                            style: const TextStyle(color: AppColors.muted),
                          ),
                          const SizedBox(height: 10),
                          _InfoRow('Approved', _money(approvedAmount)),
                          _InfoRow('Actual', _money(actual)),
                          ...details.rows,
                          if (returnedChange > 0)
                            _InfoRow(
                              'Change to return',
                              _money(returnedChange),
                            ),
                          if (channel.isMomo && charge > 0)
                            _InfoRow(
                              channel == _PaymentChannel.floatMomo
                                  ? 'Total MoMo deduction'
                                  : 'Total paid',
                              _money(actual + charge),
                            ),
                          const Divider(height: 20),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                variance.hasDifference
                                    ? Icons.info_outline
                                    : Icons.check_circle_outline,
                                size: 18,
                                color: variance.color,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  variance.message,
                                  style: TextStyle(
                                    color: variance.color,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
                if (confirmed != true || !context.mounted) return;
                setDialogState(() => saving = true);
                final saved = await _fulfilRequisition(
                  requisition,
                  purchase: details,
                  actualAmount: actual,
                  payee: receipts.isEmpty ? payee.text.trim() : '',
                  receiptNumber: receipts.isEmpty ? receipt.text.trim() : '',
                  notes: notes.text.trim(),
                  channel: channel,
                  feeAmount: charge,
                  changeDue: returnedChange > 0 ? returnedChange : null,
                  receiptAttachment: receiptAttachment,
                );
                if (!saved && context.mounted) {
                  setDialogState(() => saving = false);
                }
                if (saved && context.mounted) {
                  Navigator.pop(context);
                  if (returnedChange > 0) {
                    final updated = _requisitions
                        .where((item) => item.serverId == requisition.serverId)
                        .firstOrNull;
                    if (updated?.status == _RequisitionStatus.changeDue) {
                      _openRequisitionWorkspace(updated!);
                    }
                  }
                }
              },
              child: Form(
                key: formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _DialogSummary(
                      title: 'Approved amount',
                      value: _money(approvedAmount),
                      subtitle: requisition.title,
                      color: AppColors.blue,
                    ),
                    const SizedBox(height: 8),
                    Column(
                      children: [
                        if (requisition.payee != 'Not provided')
                          _InfoRow('Vendor / payee', requisition.payee),
                        if (advance != null || reservedPocket != null)
                          _InfoRow('Payment method', paymentLabel(channel)),
                        FormField<double>(
                          autovalidateMode: AutovalidateMode.always,
                          validator: (_) => validateSpend(amountValue),
                          builder: (field) => field.hasError
                              ? Text(
                                  field.errorText!,
                                  style: const TextStyle(color: AppColors.red),
                                )
                              : const SizedBox.shrink(),
                        ),
                        if (receipts.isEmpty &&
                            requisition.payee == 'Not provided') ...[
                          const SizedBox(height: 12),
                          const _PurchaseLabel('Vendor / payee'),
                          TextFormField(
                            key: const ValueKey('actual-spend-vendor'),
                            controller: payee,
                            decoration: const InputDecoration(
                              hintText: 'Supplier name',
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        const _PurchaseHeading('Items'),
                        if (estimate.items.isNotEmpty)
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: const Text('Requested items'),
                            children: estimate.rows,
                          ),
                        _PurchaseEditor(lines: items, onChange: updatePurchase),
                        if (changed && amountValue > 0) ...[
                          const SizedBox(height: 20),
                          const _PurchaseLabel('Reason for changes'),
                          TextFormField(
                            key: const ValueKey('actual-spend-change-reason'),
                            controller: changeReason,
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            maxLength: 1000,
                            minLines: 2,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              hintText: 'e.g. The supplier reduced the price.',
                            ),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? 'Enter a reason for the changes.'
                                : null,
                          ),
                          const SizedBox(height: 4),
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Use a separate requisition for a different purchase.',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.muted,
                              ),
                            ),
                          ),
                        ],
                        if (advance == null && reservedPocket == null) ...[
                          const SizedBox(height: 20),
                          const _PurchaseLabel('Payment method'),
                          DropdownButtonFormField<_PaymentChannel>(
                            value: channel,
                            isExpanded: true,
                            decoration: const InputDecoration(),
                            items: availableChannels
                                .map(
                                  (item) => DropdownMenuItem(
                                    value: item,
                                    child: Text(
                                      paymentLabel(item),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              if (value == null) return;
                              setDialogState(() {
                                channel = value;
                                if (!channel.isMomo) {
                                  hasMomoCharge = false;
                                  momoCharge.clear();
                                }
                              });
                            },
                          ),
                        ],
                        if (channel.isMomo &&
                            _settings.captureTransactionFees) ...[
                          const SizedBox(height: 14),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Were there MoMo charges?',
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              spacing: 8,
                              children: [
                                ChoiceChip(
                                  key: const ValueKey('momo-charge-no'),
                                  label: const Text('No'),
                                  selected: !hasMomoCharge,
                                  onSelected: (_) => setDialogState(() {
                                    hasMomoCharge = false;
                                    momoCharge.clear();
                                  }),
                                ),
                                ChoiceChip(
                                  key: const ValueKey('momo-charge-yes'),
                                  label: const Text('Yes'),
                                  selected: hasMomoCharge,
                                  onSelected: (_) => setDialogState(
                                    () => hasMomoCharge = true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (hasMomoCharge) ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const ValueKey('momo-charge-amount'),
                              controller: momoCharge,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setDialogState(() {}),
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              validator: (value) {
                                if (!hasMomoCharge) return null;
                                final fee = _strictAmount(value ?? '');
                                if (fee == null || fee <= 0) {
                                  return 'Enter the MoMo charge amount.';
                                }
                                if (channel == _PaymentChannel.floatMomo &&
                                    amountValue + fee > selectedPocketBalance) {
                                  return 'The expense and charge exceed the available MoMo balance.';
                                }
                                return null;
                              },
                              decoration: const InputDecoration(
                                labelText: 'MoMo charge',
                                prefixText: 'GH¢ ',
                                helperText:
                                    'This charge will be linked to the expense automatically.',
                              ),
                            ),
                          ],
                        ],
                        if (channel.isMomo &&
                            !_settings.captureTransactionFees) ...[
                          const SizedBox(height: 12),
                          const _InlineNotice(
                            icon: Icons.info_outline,
                            color: AppColors.amber,
                            text:
                                'MoMo charge recording is turned off in the finance settings.',
                          ),
                        ],
                        if (advance == null &&
                            requisition.fundingSource ==
                                _FundingSource.pettyCash) ...[
                          const SizedBox(height: 12),
                          _InlineNotice(
                            icon: Icons.account_balance_wallet_outlined,
                            color:
                                amountValue + momoChargeValue >
                                    selectedPocketBalance
                                ? AppColors.red
                                : AppColors.green,
                            text:
                                'The selected ${channel == _PaymentChannel.floatCash ? 'Cash' : 'MoMo'} pocket has ${_money(selectedPocketBalance)}. ${channel.isMomo && momoChargeValue > 0 ? 'Expense plus charge: ${_money(amountValue + momoChargeValue)}. ' : ''}The actual spend cannot make it negative.',
                          ),
                        ],
                        if (returnedChange > 0) ...[
                          const SizedBox(height: 12),
                          _DialogSummary(
                            title: 'Change to return',
                            value: _money(returnedChange),
                            subtitle:
                                'Return it to ${requisition.advanceDisburserName ?? 'the disburser'}, then report the return.',
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    _FormSection(
                      title: 'Supplier receipts',
                      flat: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (receipts.isNotEmpty) ...[
                            const Text(
                              'Enter each receipt separately. The total must match the actual spend.',
                            ),
                            const SizedBox(height: 10),
                            _PurchaseEditor(
                              lines: receipts,
                              receipts: true,
                              expectedCents: _purchaseTotal(items),
                              onChange: updatePurchase,
                            ),
                          ] else ...[
                            const _PurchaseLabel('Receipt number'),
                            TextField(
                              controller: receipt,
                              decoration: const InputDecoration(
                                hintText:
                                    'Optional · Receipt or invoice number',
                              ),
                            ),
                            TextButton.icon(
                              icon: const Icon(Icons.add),
                              label: const Text('Add supplier receipts'),
                              onPressed: () => setDialogState(() {
                                receipts.add(
                                  _PurchaseLine(
                                    name: payee.text,
                                    reference: receipt.text.trim(),
                                  ),
                                );
                              }),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              border: Border.all(color: _border),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: receiptAttachment == null
                                ? Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              receipts.isEmpty
                                                  ? 'Receipt photo or PDF'
                                                  : 'One attachment for all receipts',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              receipts.isEmpty
                                                  ? 'Optional · JPG, PNG or PDF · up to 10 MB'
                                                  : 'Combine scans into one PDF · up to 10 MB',
                                              style: const TextStyle(
                                                color: _muted,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          final result =
                                              await picker.FilePicker.pickFiles(
                                                type: picker.FileType.custom,
                                                allowedExtensions: const [
                                                  'jpg',
                                                  'jpeg',
                                                  'png',
                                                  'pdf',
                                                ],
                                                withData: true,
                                              );
                                          if (result == null ||
                                              result.files.isEmpty) {
                                            return;
                                          }
                                          final file = result.files.single;
                                          if (file.size > 10 * 1024 * 1024) {
                                            setDialogState(
                                              () => attachmentError =
                                                  'Receipt files must be 10 MB or smaller.',
                                            );
                                            return;
                                          }
                                          if (file.bytes == null) {
                                            setDialogState(
                                              () => attachmentError =
                                                  'The selected receipt could not be read.',
                                            );
                                            return;
                                          }
                                          setDialogState(() {
                                            receiptAttachment = file;
                                            attachmentError = null;
                                          });
                                        },
                                        icon: const Icon(
                                          Icons.attach_file_rounded,
                                        ),
                                        label: const Text('Attach file'),
                                      ),
                                    ],
                                  )
                                : Row(
                                    children: [
                                      const Icon(
                                        Icons.description_outlined,
                                        color: _green,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              receiptAttachment!.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              _fileSizeLabel(
                                                receiptAttachment!.size,
                                              ),
                                              style: const TextStyle(
                                                color: _muted,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Remove attachment',
                                        onPressed: () => setDialogState(
                                          () => receiptAttachment = null,
                                        ),
                                        icon: const Icon(Icons.close_rounded),
                                      ),
                                    ],
                                  ),
                          ),
                          if (attachmentError != null) ...[
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                attachmentError!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextField(
                            controller: notes,
                            minLines: 2,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              labelText: 'Notes',
                              hintText: 'Optional context for audit review',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openCreateRequisitionDialog({_RequisitionRecord? existing}) {
    final items = _purchaseLinesFor(existing);
    _FundingSource? fundingSource =
        existing?.fundingSource ??
        (_tab == _ExpenseTab.pettyCash && _financeLedgerPage == null
            ? _FundingSource.pettyCash
            : null);
    if (existing?.fundingUnselected == true) fundingSource = null;
    final reason = TextEditingController(text: existing?.notes ?? '');
    final verbalApprover = TextEditingController(
      text: existing?.verbalApprover ?? '',
    );
    bool emergencyApproval = existing?.isEmergency ?? false;
    var verbalAuthorizationConfirmed = false;
    var pettyCashPocket =
        existing?.pettyCashPocket ?? _PaymentChannel.floatCash;
    int? approverId = existing?.approverUserId;
    final formKey = GlobalKey<FormState>();
    String? formError;
    var validationAttempted = false;
    var submitting = false;
    int? draftId = existing?.serverId;

    Map<String, dynamic> draftFields() => {
      'fundingSource': fundingSource?.apiValue,
      'purchaseDetails': {
        'draftItems': [for (final line in items) line.draftItem],
      },
      'reason': reason.text,
      'emergency': emergencyApproval,
      if (fundingSource == _FundingSource.pettyCash && !emergencyApproval)
        'pettyCashPocket': pettyCashPocket.apiValue,
      'approverUserId': approverId,
      if (emergencyApproval) 'verbalApprover': verbalApprover.text,
    };
    var lastSaved = jsonEncode(draftFields());
    var askingToLeave = false;

    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final purchase = _PurchaseDetails(items: items);
          final value = _purchaseTotal(items) / 100;
          String? validateEstimate(double estimate) {
            if (estimate <= 0) return 'Enter an amount greater than zero.';
            if (fundingSource == _FundingSource.pettyCash &&
                estimate > _settings.floatCeiling) {
              return 'Maximum petty-cash request is ${_money(_settings.floatCeiling)}. Select School funds for a larger request.';
            }
            return null;
          }

          final automaticApproval =
              fundingSource == _FundingSource.pettyCash &&
              !emergencyApproval &&
              _settings.autoApprovePettyCash &&
              value > 0 &&
              value <= _settings.autoApprovalLimit;
          Future<void> save({required bool draft}) async {
            if (submitting) return;
            setDialogState(() {
              if (!draft) validationAttempted = true;
              formError = null;
            });
            if (!draft && !(formKey.currentState?.validate() ?? false)) return;
            final termId = _academicTermId;
            if (termId == null) {
              setDialogState(
                () => formError =
                    'The current academic term is not available. Refresh the page and try again.',
              );
              return;
            }
            setDialogState(() => submitting = true);
            try {
              final payload = draftFields();
              payload['academicTermId'] = termId;
              if (!draft) {
                payload.addAll({
                  'description': purchase.title,
                  'category': purchase.category,
                  'requestedAmount': value,
                  'purchaseDetails': purchase.toJson(),
                  if (existing == null)
                    'expenseDate': DateTime.now()
                        .toIso8601String()
                        .split('T')
                        .first,
                  'reason': reason.text.trim(),
                  'notes': reason.text.trim(),
                  'advanceToRequester':
                      fundingSource == _FundingSource.schoolFunds &&
                      !emergencyApproval,
                  if (emergencyApproval)
                    'verbalAuthorizationConfirmed':
                        verbalAuthorizationConfirmed,
                  'verbalApprover':
                      emergencyApproval && verbalApprover.text.trim().isNotEmpty
                      ? verbalApprover.text.trim()
                      : null,
                });
                if (automaticApproval) payload.remove('approverUserId');
              }
              final path =
                  '/api/schools/${widget.customSchoolId}/finance/requisitions';
              var requisitionId = draftId;
              final saved = requisitionId == null
                  ? await _financeApi.post(path, body: payload)
                  : await _financeApi.put(
                      '$path/$requisitionId',
                      body: payload,
                    );
              requisitionId ??= _nullableServerId(_asMap(saved)['id']);
              if (requisitionId == null) {
                throw const FinanceApiException(
                  'The requisition was saved without a server ID.',
                );
              }
              draftId = requisitionId;
              if (draft) {
                final records = _requisitionRecords([saved]);
                if (records.isEmpty ||
                    records.first.status != _RequisitionStatus.draft ||
                    records.first.purchase.draftItems.isEmpty) {
                  throw const FinanceApiException(
                    'Could not confirm that the draft was saved.',
                  );
                }
                if (!context.mounted) return;
                if (!mounted) {
                  Navigator.pop(context);
                  return;
                }
                setState(() {
                  _requisitions = [
                    records.first,
                    ..._requisitions.where(
                      (item) => item.serverId != requisitionId,
                    ),
                  ];
                  _tab = _ExpenseTab.requisitions;
                  _financeLedgerPage = null;
                  _requisitionFilter = 'All';
                  _requisitionFundingFilter = 'All funding';
                });
                Navigator.pop(context);
                _snack('Draft saved. Continue editing from Requisitions.');
                return;
              }
              lastSaved = jsonEncode(draftFields());
              final submitted = await _financeApi.post(
                '/api/schools/${widget.customSchoolId}/finance/requisitions/$requisitionId/submit',
              );
              final submittedStatus = _requisitionStatus(
                _asMap(submitted)['status'],
              );
              await _loadFinanceWorkspace(showLoading: false);
              if (!mounted) return;
              _snack(
                submittedStatus == _RequisitionStatus.approved
                    ? 'Requisition automatically approved under the school petty-cash policy.'
                    : emergencyApproval
                    ? 'Emergency requisition submitted for approval.'
                    : existing == null
                    ? 'Requisition submitted for approval.'
                    : 'Requisition updated and resubmitted for approval.',
              );
              if (context.mounted) Navigator.pop(context);
            } on FinanceApiException catch (error) {
              if (context.mounted) {
                setDialogState(() => formError = error.message);
              }
            } catch (_) {
              if (context.mounted) {
                setDialogState(
                  () => formError = draft
                      ? 'Could not save this draft. Try again.'
                      : existing == null
                      ? 'The requisition could not be submitted.'
                      : 'The requisition changes could not be resubmitted.',
                );
              }
            } finally {
              if (context.mounted) setDialogState(() => submitting = false);
            }
          }

          Future<void> leave() async {
            if (submitting || askingToLeave || !context.mounted) return;
            if (lastSaved == jsonEncode(draftFields())) {
              Navigator.pop(context);
              return;
            }
            askingToLeave = true;
            final choice = await showDialog<String>(
              context: context,
              builder: (promptContext) => AlertDialog(
                title: const Text('Save your changes?'),
                content: const Text(
                  'You can finish this requisition later. Saving a draft keeps it out of approvals.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(promptContext),
                    child: const Text('Keep editing'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(promptContext, 'discard'),
                    child: const Text('Discard'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(promptContext, 'save'),
                    child: const Text('Save draft'),
                  ),
                ],
              ),
            );
            askingToLeave = false;
            if (!context.mounted) return;
            if (choice == 'discard') Navigator.pop(context);
            if (choice == 'save') await save(draft: true);
          }

          return PopScope<void>(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) leave();
            },
            child: FinanceFormDialog(
              onDismiss: leave,
              purchaseStyle: true,
              title: existing == null ? 'New requisition' : 'Edit requisition',
              persistentActions: [
                _PurchaseTotal(amount: value, label: 'Estimated total'),
              ],
              showSecondaryAction: MediaQuery.sizeOf(context).width >= 490,
              subtitle: existing == null
                  ? emergencyApproval
                        ? 'Confirm the verbal authorisation for this purchase.'
                        : automaticApproval
                        ? 'This request will be approved automatically.'
                        : 'Get approval before you spend'
                  : existing.purchase.draftItems.isNotEmpty
                  ? '${existing.id} · Draft'
                  : '${existing.id} is now a draft. Save and resubmit it for approval.',
              primaryLabel: submitting
                  ? 'Submitting…'
                  : existing == null || existing.purchase.draftItems.isNotEmpty
                  ? automaticApproval || emergencyApproval
                        ? 'Submit request'
                        : 'Send for approval'
                  : 'Save and resubmit',
              onPrimary: submitting ? null : () => save(draft: false),
              child: Form(
                key: formKey,
                autovalidateMode: validationAttempted
                    ? AutovalidateMode.onUserInteraction
                    : AutovalidateMode.disabled,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (formError != null) ...[
                      _InlineNotice(
                        icon: Icons.error_outline,
                        color: AppColors.red,
                        text: formError!,
                      ),
                      const SizedBox(height: 14),
                    ],
                    _FormSection(
                      title: 'Pay from',
                      flat: true,
                      child: FormField<_FundingSource>(
                        initialValue: fundingSource,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (_) {
                          if (fundingSource == null) {
                            return 'Select how this purchase will be funded.';
                          }
                          if (fundingSource == _FundingSource.pettyCash &&
                              _float.status != _FloatStatus.active) {
                            return 'The petty-cash cycle must be active before requesting from the float.';
                          }
                          return null;
                        },
                        builder: (field) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final source in _FundingSource.values) ...[
                              if (source != _FundingSource.values.first)
                                const SizedBox(height: 10),
                              _FundingOption(
                                source: source,
                                selected: fundingSource,
                                emergency: emergencyApproval,
                                onChanged: (value) {
                                  field.didChange(value);
                                  setDialogState(() => fundingSource = value);
                                },
                              ),
                            ],
                            if (fundingSource == _FundingSource.pettyCash &&
                                !emergencyApproval) ...[
                              const SizedBox(height: 14),
                              const _PurchaseLabel('Petty cash pocket'),
                              DropdownButtonFormField<_PaymentChannel>(
                                key: const ValueKey(
                                  'requisition-petty-cash-pocket',
                                ),
                                value: pettyCashPocket,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white,
                                ),
                                items: [
                                  DropdownMenuItem(
                                    value: _PaymentChannel.floatCash,
                                    child: Text(
                                      'Cash · ${_money(_cashAvailable)} available',
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: _PaymentChannel.floatMomo,
                                    child: Text(
                                      'MoMo · ${_money(_momoAvailable)} available',
                                    ),
                                  ),
                                ],
                                onChanged: (value) {
                                  if (value != null) {
                                    setDialogState(
                                      () => pettyCashPocket = value,
                                    );
                                  }
                                },
                              ),
                            ],
                            if (existing != null) ...[
                              const SizedBox(height: 8),
                              const _InlineNotice(
                                icon: Icons.info_outline,
                                color: AppColors.blue,
                                text:
                                    'Changing the funding source applies the new route\'s rules and requires fresh approval when you resubmit.',
                              ),
                            ],
                            if (field.hasError) ...[
                              const SizedBox(height: 6),
                              Text(
                                field.errorText!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (fundingSource == _FundingSource.pettyCash) ...[
                      const SizedBox(height: 14),
                      _InlineNotice(
                        icon: Icons.account_balance_wallet_outlined,
                        color: value > _settings.floatCeiling
                            ? AppColors.red
                            : const Color(0xFF465B57),
                        subdued: value <= _settings.floatCeiling,
                        text:
                            'Petty-cash requests cannot exceed the ${_money(_settings.floatCeiling)} single expense limit. '
                            '${emergencyApproval ? 'The pocket balance is checked when the spend is recorded.' : 'Approval reserves the requested amount in the selected pocket until you record the spend or the approval ends.'} '
                            'This request will expire ${_settings.requisitionExpiryDays} days after submission.${_settings.autoApprovePettyCash && !emergencyApproval ? ' Standard requests up to ${_money(_settings.autoApprovalLimit)} are eligible for automatic approval.' : ''}',
                      ),
                    ],
                    const SizedBox(height: 20),
                    _FormSection(
                      title: 'What are you buying?',
                      flat: true,
                      child: Column(
                        children: [
                          _PurchaseEditor(
                            lines: items,
                            onChange: () => setDialogState(() {
                              verbalAuthorizationConfirmed = false;
                            }),
                          ),
                          FormField<double>(
                            autovalidateMode: AutovalidateMode.always,
                            validator: (_) =>
                                value > 0 ? validateEstimate(value) : null,
                            builder: (field) => field.hasError
                                ? Text(
                                    field.errorText!,
                                    style: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    const _PurchaseHeading('Approval'),
                    const _PurchaseLabel('Reason'),
                    TextFormField(
                      key: const ValueKey('purchase-reason'),
                      controller: reason,
                      minLines: 2,
                      maxLines: 5,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Explain why this request is needed.'
                          : null,
                      decoration: const InputDecoration(
                        hintText: 'Why is this needed?',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SegmentedChoice<bool>(
                          value: emergencyApproval,
                          options: const [false, true],
                          labelOf: (value) => value
                              ? 'Emergency purchase'
                              : 'Standard approval',
                          onChanged: (value) => setDialogState(() {
                            emergencyApproval = value;
                            verbalAuthorizationConfirmed = false;
                          }),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          emergencyApproval
                              ? 'Choose who will formally approve the expense within 24 hours.'
                              : automaticApproval
                              ? 'No approver is required at this amount.'
                              : 'Submit for approval before purchasing.',
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 13,
                          ),
                        ),
                        if (!automaticApproval) ...[
                          const SizedBox(height: 12),
                          ApproverFormField<int>(
                            value: approverId,
                            openInPopup: true,
                            decoration: InputDecoration(
                              labelText: emergencyApproval
                                  ? 'Select ratifying approver'
                                  : 'Select approver',
                              hintText: 'Choose who will decide this request',
                            ),
                            validator: (value) => value == null
                                ? emergencyApproval
                                      ? 'Select the ratifying approver.'
                                      : 'Select an approver.'
                                : null,
                            options: _topUpApprovers
                                .where(
                                  (actor) => actor.id != widget.currentUserId,
                                )
                                .map(
                                  (actor) => ApproverOption<int>(
                                    value: actor.id,
                                    name: actor.name,
                                    role: actor.role,
                                  ),
                                )
                                .toList(),
                            onChanged: (value) =>
                                setDialogState(() => approverId = value),
                          ),
                        ],
                        if (emergencyApproval) ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: verbalApprover,
                            onChanged: (_) => setDialogState(() {
                              verbalAuthorizationConfirmed = false;
                            }),
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? 'Enter who gave verbal approval.'
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Who gave verbal authorisation?',
                            ),
                          ),
                          FormField<bool>(
                            key: ValueKey((verbalApprover.text, value)),
                            validator: (_) => verbalAuthorizationConfirmed
                                ? null
                                : 'Confirm the verbal authorisation before submitting.',
                            builder: (field) => CheckboxListTile(
                              key: const ValueKey(
                                'verbal-authorization-confirmation',
                              ),
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: verbalAuthorizationConfirmed,
                              onChanged:
                                  value > 0 &&
                                      verbalApprover.text.trim().isNotEmpty
                                  ? (checked) => setDialogState(() {
                                      verbalAuthorizationConfirmed =
                                          checked == true;
                                      field.didChange(
                                        verbalAuthorizationConfirmed,
                                      );
                                    })
                                  : null,
                              title: Text(
                                value > 0 &&
                                        verbalApprover.text.trim().isNotEmpty
                                    ? 'I confirm that ${verbalApprover.text.trim()} verbally authorised ${_money(value)} for this purchase.'
                                    : 'Enter the name and amount to confirm verbal authorisation.',
                              ),
                              subtitle: field.errorText == null
                                  ? null
                                  : Text(
                                      field.errorText!,
                                      style: const TextStyle(
                                        color: AppColors.red,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _editRequisition(_RequisitionRecord item) async {
    if (!_isCurrentUser(item.requesterUserId)) {
      _snack('Only the requester can edit this requisition.');
      return;
    }
    if (item.fundingSource != _FundingSource.pettyCash &&
        item.status != _RequisitionStatus.draft) {
      _snack('Only petty-cash requisitions can be edited here.');
      return;
    }
    if (item.serverId == null) {
      _snack(
        'This requisition cannot be edited because its server ID is missing.',
      );
      return;
    }
    try {
      var draft = item;
      if (item.status != _RequisitionStatus.draft) {
        final response = await _financeApi.post(
          '/api/schools/${widget.customSchoolId}/finance/requisitions/${item.serverId}/edit',
        );
        final records = _requisitionRecords([response]);
        if (records.isEmpty) {
          throw const FinanceApiException(
            'The requisition was returned without its draft details.',
          );
        }
        draft = records.first;
      }
      await _loadFinanceWorkspace(showLoading: false);
      if (!mounted) return;
      _snack('${item.id} is now a draft.');
      _openCreateRequisitionDialog(existing: draft);
    } on FinanceApiException catch (error) {
      if (mounted) _snack(error.message);
    } catch (_) {
      if (mounted) _snack('The requisition could not be opened for editing.');
    }
  }

  void _openRequisitionWorkspace(_RequisitionRecord requisition) {
    final isShopRefund = requisition.shopRefundId != null;
    if (isShopRefund && _canViewAllFinance) {
      _showShopRefunds();
      return;
    }
    if (_canReviewRequisition(requisition)) {
      _approveRequisition(requisition);
      return;
    }
    final expense = _expenses
        .where(
          (candidate) =>
              candidate.requisitionId == requisition.id ||
              candidate.requisitionId == requisition.serverId?.toString(),
        )
        .firstOrNull;
    final status = requisition.status;
    final isRequester = _isCurrentUser(requisition.requesterUserId);
    final advanceTask = _advanceTask(requisition);
    final canEdit =
        !isShopRefund &&
        requisition.advanceAmount == null &&
        expense == null &&
        isRequester &&
        (requisition.fundingSource == _FundingSource.pettyCash ||
            status == _RequisitionStatus.draft) &&
        status != _RequisitionStatus.cancelled &&
        status != _RequisitionStatus.fulfilled;
    final canCancel =
        !isShopRefund &&
        requisition.advanceAmount == null &&
        isRequester &&
        status != _RequisitionStatus.fulfilled &&
        status != _RequisitionStatus.cancelled &&
        status != _RequisitionStatus.rejected;
    final canRevoke =
        _canApproveFinance &&
        (_isAssignedRequisitionApprover(requisition) ||
            (requisition.approverUserId == null && !isRequester)) &&
        (status == _RequisitionStatus.awaitingRelease ||
            (status == _RequisitionStatus.awaitingSpend &&
                requisition.pettyCashPocket != null));
    final canRecordSpend =
        !isShopRefund &&
        expense == null &&
        (isRequester || requisition.requesterUserId == null) &&
        (status == _RequisitionStatus.approved ||
            status == _RequisitionStatus.awaitingSpend ||
            (requisition.isEmergency && status == _RequisitionStatus.pending));
    final continueDraft = canEdit && status == _RequisitionStatus.draft;
    final hasPurpose =
        requisition.notes.trim().isNotEmpty &&
        requisition.notes.trim().toLowerCase() !=
            requisition.title.trim().toLowerCase();
    final summaryTitle = expense != null
        ? 'Actual spend'
        : requisition.approvedAmount != null
        ? 'Approved amount'
        : 'Requested amount';
    final amount =
        expense?.amount ??
        requisition.approvedAmount ??
        requisition.requestedAmount;
    Future<dynamic>? history;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        Future<void> edit() async {
          Navigator.pop(dialogContext);
          await Future<void>.delayed(const Duration(milliseconds: 250));
          if (mounted) await _editRequisition(requisition);
        }

        final (primaryLabel, onPrimary) = switch (true) {
          _ when advanceTask != null => (
            advanceTask.label,
            () => _openAdvanceAction(requisition, advanceTask),
          ),
          _ when canRecordSpend => (
            'Record actual spend',
            () => _openRecordExpenseDialog(requisition: requisition),
          ),
          _ when expense != null => (
            'Open expense',
            () => _openExpenseDetailDialog(expense),
          ),
          _ => (null, null),
        };
        final editFirst = canEdit && (continueDraft || onPrimary == null);
        return FinanceFormDialog(
          title: requisition.title,
          subtitle: [
            requisition.id,
            if (requisition.isEmergency) 'Emergency',
          ].join(' · '),
          actionsAtTop: true,
          primaryLabel: editFirst
              ? (continueDraft ? 'Continue editing' : 'Edit requisition')
              : primaryLabel,
          width: 620,
          showSecondaryAction: false,
          onPrimary: editFirst
              ? edit
              : onPrimary == null
              ? null
              : () {
                  Navigator.pop(dialogContext);
                  onPrimary();
                },
          persistentActions: [
            if (_canApproveFinance &&
                expense?.approvalStatus ==
                    _ExpenseApprovalStatus.pendingRatification)
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  _ratifyExpense(expense!);
                },
                child: const Text('Ratify emergency'),
              ),
            if (_canApproveFinance &&
                expense?.varianceStatus == _VarianceStatus.pendingReview)
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  _openVarianceReviewDialog(expense!);
                },
                child: const Text('Review variance'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                status.label,
                style: TextStyle(
                  color: status.color,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              _DialogSummary(
                title: summaryTitle,
                value: _money(amount),
                subtitle: isShopRefund
                    ? 'Main school account'
                    : requisition.fundingSource.label,
              ),
              if (requisition.pettyCashPocket case final pocket?)
                _InfoRow(
                  status == _RequisitionStatus.awaitingSpend
                      ? 'Reserved from'
                      : 'Petty-cash pocket',
                  pocket.label,
                ),
              if (requisition.advanceAmount != null)
                _InfoRow(
                  'Released to requester',
                  _money(requisition.advanceAmount!),
                ),
              if (requisition.advanceChangeAmount case final change?)
                _InfoRow(
                  status == _RequisitionStatus.fulfilled
                      ? 'Change received'
                      : status == _RequisitionStatus.changeDisputed
                      ? 'Full amount due'
                      : 'Change for ${requisition.advanceDisburserName ?? 'the disburser'}',
                  _money(change),
                ),
              if (requisition.advanceReportedAmount != null)
                _InfoRow(
                  status == _RequisitionStatus.changeDisputed
                      ? 'Disburser counted'
                      : 'Requester reported',
                  _money(requisition.advanceReportedAmount!),
                ),
              if (status == _RequisitionStatus.changeDisputed)
                Text(
                  isRequester
                      ? 'Settle the difference with ${requisition.advanceDisburserName ?? 'the disburser'}, then report the full return again.'
                      : 'The full amount is due. The requester must report the corrected return.',
                ),
              if (requisition.payee != 'Not provided')
                _InfoRow('Payee', requisition.payee),
              if (requisition.purchase.items.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    'Requested items (${requisition.purchase.items.length})',
                  ),
                  children: requisition.purchase.rows,
                ),
              if (expense?.purchase.hasDetails == true)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Actual purchase'),
                  children: expense!.purchase.rows,
                ),
              if (requisition.isEmergency &&
                  status == _RequisitionStatus.pending)
                const _InlineNotice(
                  icon: Icons.emergency_outlined,
                  color: AppColors.amber,
                  text:
                      'A head teacher must ratify the payment after it is recorded.',
                ),
              const SizedBox(height: 12),
              StatefulBuilder(
                builder: (context, setDetailsState) => ExpansionTile(
                  title: const Text('More details'),
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  onExpansionChanged: (expanded) {
                    if (!expanded || history != null) return;
                    setDetailsState(() {
                      history = requisition.serverId == null
                          ? Future<dynamic>.value(const <dynamic>[])
                          : _financeApi.get(
                              '/api/schools/${widget.customSchoolId}/finance/notes',
                              query: {
                                'parentType': 'REQUISITION',
                                'parentId': '${requisition.serverId}',
                              },
                            );
                    });
                  },
                  children: [
                    if (requisition.advanceDisburserName != null)
                      _InfoRow('Disburser', requisition.advanceDisburserName!),
                    if (requisition.advanceReference != null)
                      _InfoRow(
                        'Disbursement reference',
                        requisition.advanceReference!,
                      ),
                    if (hasPurpose) _InfoRow('Purpose', requisition.notes),
                    _InfoRow('Category', requisition.category),
                    _InfoRow('Requested by', requisition.requestedBy),
                    _InfoRow('Requested on', _date(requisition.requestedAt)),
                    if (requisition.approver != null)
                      _InfoRow('Approver', requisition.approver!),
                    if (_hasUsableDate(requisition.expiresAt))
                      _InfoRow(
                        'Validity',
                        _requisitionExpiryLabel(requisition.expiresAt),
                      ),
                    if (requisition.isEmergency &&
                        requisition.verbalApprover != null)
                      _InfoRow('Verbal approver', requisition.verbalApprover!),
                    if (expense != null) ...[
                      if (requisition.approvedAmount != null)
                        _InfoRow(
                          'Approved amount',
                          _money(requisition.approvedAmount!),
                        ),
                      _InfoRow('Expense reference', expense.expenseId),
                      _InfoRow('Payment channel', expense.channel.label),
                      _InfoRow('Expense status', expense.status.label),
                      if (expense.approvedAmount != null)
                        _InfoRow('Variance', expense.varianceLabel),
                      if (expense.receiptNumber.isNotEmpty)
                        _InfoRow('Receipt', expense.receiptNumber),
                    ],
                    const SizedBox(height: 12),
                    _FormSection(
                      title: 'Approval history',
                      child: FutureBuilder<dynamic>(
                        future: history,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (snapshot.hasError) {
                            return const Text(
                              'Approval history could not be loaded.',
                            );
                          }
                          final entries = _financeHistoryEntries(snapshot.data);
                          if (entries.isEmpty) {
                            return const Text(
                              'No approval events have been recorded yet.',
                            );
                          }
                          return Column(
                            children: [
                              for (final entry in entries)
                                _ActionTile(
                                  icon: entry.icon,
                                  iconColor: entry.color,
                                  title: entry.label,
                                  subtitle: entry.requisitionSubtitle(
                                    requisition,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    if (canEdit && !editFirst || canCancel || canRevoke) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          if (canEdit && !editFirst)
                            TextButton(
                              onPressed: edit,
                              child: const Text('Edit requisition'),
                            ),
                          if (canCancel || canRevoke)
                            TextButton(
                              onPressed: () async {
                                Navigator.pop(dialogContext);
                                await Future<void>.delayed(
                                  const Duration(milliseconds: 250),
                                );
                                if (mounted) {
                                  await _cancelRequisition(
                                    requisition,
                                    revoke: canRevoke,
                                  );
                                }
                              },
                              child: Text(
                                canRevoke
                                    ? status ==
                                              _RequisitionStatus.awaitingRelease
                                          ? 'Revoke disbursement assignment'
                                          : 'Revoke approval'
                                    : 'Cancel requisition',
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<bool> _fulfilRequisition(
    _RequisitionRecord requisition, {
    required _PurchaseDetails purchase,
    required double actualAmount,
    required String payee,
    required String receiptNumber,
    required String notes,
    required _PaymentChannel channel,
    required double feeAmount,
    double? changeDue,
    picker.PlatformFile? receiptAttachment,
  }) async {
    if (requisition.status != _RequisitionStatus.approved &&
        requisition.status != _RequisitionStatus.awaitingSpend &&
        !(requisition.isEmergency &&
            requisition.status == _RequisitionStatus.pending)) {
      _snack('Only approved requisitions can be fulfilled.');
      return false;
    }
    if (_hasUsableDate(requisition.expiresAt) &&
        DateTime.now().isAfter(requisition.expiresAt)) {
      _snack('This requisition has expired and must be reactivated.');
      return false;
    }

    final approved =
        requisition.approvedAmount ??
        (requisition.isEmergency ? requisition.requestedAmount : null);
    if (approved == null) {
      _snack('Approve this requisition before recording actual spend.');
      return false;
    }
    if (requisition.serverId == null) {
      _snack('This requisition is missing its server ID.');
      return false;
    }
    final difference = actualAmount - approved;
    final hasVariance = difference.abs() > 0.005;
    final pocket = switch (channel) {
      _PaymentChannel.floatCash => 'CASH',
      _PaymentChannel.floatMomo => 'MOMO',
      _ => null,
    };
    try {
      final created = await _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/requisitions/${requisition.serverId}/actual-spend',
        body: {
          'actualAmount': actualAmount,
          if (purchase.hasDetails) 'purchaseDetails': purchase.toJson(),
          if (pocket != null) 'pocket': pocket,
          'paymentChannel': channel.apiValue,
          'feeAmount': feeAmount,
          'vendor': payee.isEmpty ? null : payee,
          'category': purchase.category,
          'transactionDate': DateTime.now().toIso8601String().split('T').first,
          'receiptNumber': receiptNumber.trim().isEmpty
              ? null
              : receiptNumber.trim(),
          'notes': notes.trim(),
          'confirmDuplicate': false,
        },
      );

      String? attachmentError;
      if (receiptAttachment != null) {
        final transactionId = _financeTransactionId(created);
        if (transactionId == null) {
          attachmentError =
              'The expense was recorded, but its receipt could not be linked.';
        } else {
          try {
            await _uploadExpenseReceipt(
              transactionId: transactionId,
              attachment: receiptAttachment,
            );
          } on FinanceApiException catch (error) {
            attachmentError =
                'The expense was recorded, but the receipt was not attached: ${error.message}';
          }
        }
      }

      await _loadFinanceWorkspace(showLoading: false);
      if (attachmentError != null) {
        _snack('$attachmentError Open the expense to attach it again.');
      } else {
        _snack(
          changeDue != null
              ? 'Expense recorded. Return ${_money(changeDue)} and report the handover.'
              : requisition.isEmergency
              ? 'Emergency expense recorded. Formal ratification is required.'
              : hasVariance
              ? 'Expense recorded. The ${difference > 0 ? 'higher' : 'lower'} actual amount is awaiting variance review.'
              : 'Requisition fulfilled with the approved amount.',
        );
      }
      return true;
    } on FinanceApiException catch (error) {
      _snack(error.message);
      return false;
    }
  }

  Future<void> _uploadExpenseReceipt({
    required int transactionId,
    required picker.PlatformFile attachment,
  }) async {
    final bytes = attachment.bytes;
    if (bytes == null) {
      throw const FinanceApiException(
        'The selected receipt could not be read.',
      );
    }
    final contentType = _receiptContentType(attachment.name);
    final upload = await _financeApi.post(
      '/api/schools/${widget.customSchoolId}/finance/transactions/$transactionId/receipt/upload-url',
      body: {
        'fileName': attachment.name,
        'contentType': contentType,
        'fileSize': attachment.size,
      },
    );
    if (upload is! Map) {
      throw const FinanceApiException(
        'The receipt upload could not be prepared.',
      );
    }
    final uploadUrl = '${upload['uploadUrl'] ?? ''}'.trim();
    final storageKey = '${upload['storageKey'] ?? ''}'.trim();
    if (uploadUrl.isEmpty || storageKey.isEmpty) {
      throw const FinanceApiException(
        'The receipt upload could not be prepared.',
      );
    }
    await _financeApi.uploadToPresignedUrl(
      uploadUrl: uploadUrl,
      bytes: bytes,
      contentType: contentType,
    );
    await _financeApi.post(
      '/api/schools/${widget.customSchoolId}/finance/transactions/$transactionId/receipt/confirm',
      body: {
        'storageKey': storageKey,
        'fileName': attachment.name,
        'contentType': contentType,
      },
    );
  }

  Future<void> _openExpenseReceipt(_ExpenseRecord item) async {
    if (item.serverId == null || !item.hasReceiptAttachment) {
      _snack('No receipt file is attached to this expense.');
      return;
    }
    try {
      prepareDocumentWindow();
      final response = await _financeApi.get(
        '/api/schools/${widget.customSchoolId}/finance/transactions/${item.serverId}/receipt/view-url',
      );
      final viewUrl = _asText(_asMap(response)['viewUrl']);
      if (viewUrl.isEmpty) {
        throw const FinanceApiException(
          'The receipt link could not be prepared.',
        );
      }
      await openDocumentUrl(viewUrl);
    } on FinanceApiException catch (error) {
      _snack(error.message);
    } catch (_) {
      _snack('The receipt could not be opened.');
    }
  }

  Future<void> _openChangeDialog(
    _RequisitionRecord item,
    _AdvanceAction action,
  ) async {
    final due = item.advanceChangeAmount;
    if (item.serverId == null ||
        due == null ||
        due <= 0 ||
        _advanceTask(item) != action) {
      return;
    }
    final confirming = action == _AdvanceAction.confirmChange;
    final recipient = item.advanceDisburserName ?? 'the disburser';
    var entered = '';
    var confirmed = false;
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final received = _exactMoneyInput(entered);
          final matches = received == due;
          final discrepancy = confirming && received != null && !matches;
          return FinanceFormDialog(
            title: action.label,
            subtitle: '${item.id} · ${item.title}',
            primaryLabel: !confirming
                ? 'Report return'
                : discrepancy
                ? 'Report discrepancy'
                : 'Confirm receipt',
            onPrimary: saving || (!discrepancy && !confirmed)
                ? null
                : () async {
                    update(() => saving = true);
                    final endpoint = !confirming
                        ? 'report-change'
                        : discrepancy
                        ? 'dispute-change'
                        : 'confirm-change';
                    final saved = await _runFinanceMutation(
                      request: () => _financeApi.post(
                        '/api/schools/${widget.customSchoolId}/finance/requisitions/${item.serverId}/$endpoint',
                        body: confirming
                            ? {
                                'amount': received,
                                if (!discrepancy)
                                  'possessionConfirmed': confirmed,
                              }
                            : {
                                'amount': due,
                                'disburserUserId': item.advanceDisburserId,
                                'possessionConfirmed': confirmed,
                              },
                      ),
                      successMessage: !confirming
                          ? 'Return reported. Waiting for $recipient to confirm receipt.'
                          : discrepancy
                          ? 'Discrepancy reported. The full ${_money(due)} remains due.'
                          : 'Change confirmed. Requisition closed.',
                    );
                    if (!context.mounted) return;
                    if (saved) {
                      Navigator.pop(context);
                    } else {
                      update(() => saving = false);
                    }
                  },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DialogSummary(
                  title: confirming ? 'Change expected' : 'Change returned',
                  value: _money(due),
                  subtitle: confirming
                      ? 'From ${item.requestedBy}'
                      : 'To $recipient',
                ),
                const SizedBox(height: 14),
                if (confirming) ...[
                  TextField(
                    key: const ValueKey('advance-change-received'),
                    enabled: !saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (value) => update(() {
                      entered = value;
                      confirmed = false;
                    }),
                    decoration: InputDecoration(
                      labelText: 'Amount received',
                      prefixText: 'GH¢ ',
                      errorText: discrepancy
                          ? '${_money((received - due).abs())} ${received < due ? 'short' : 'over'}. The full ${_money(due)} remains due.'
                          : entered.isNotEmpty && received == null
                          ? 'Enter a valid amount with up to two decimal places.'
                          : null,
                      errorMaxLines: 3,
                      suffixIcon: matches
                          ? const Icon(
                              Icons.check_circle_outline,
                              color: AppColors.green,
                            )
                          : null,
                    ),
                  ),
                  if (!discrepancy) ...[
                    const SizedBox(height: 12),
                    _ExactReceiptConfirmation(
                      key: const ValueKey('advance-change-confirmed'),
                      amount: due,
                      sender: item.requestedBy,
                      requirePossession: true,
                      value: confirmed,
                      onChanged: saving || !matches
                          ? null
                          : (value) => update(() => confirmed = value == true),
                    ),
                  ],
                ] else
                  CheckboxListTile(
                    key: const ValueKey('advance-change-possession'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: confirmed,
                    onChanged: saving
                        ? null
                        : (value) => update(() => confirmed = value == true),
                    title: Text(
                      'I confirm that ${_money(due)} is now in the possession of $recipient.',
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openAdvanceAction(
    _RequisitionRecord item,
    _AdvanceAction action,
  ) async {
    final id = item.serverId;
    if (id == null) return;
    if (action == _AdvanceAction.reportChange ||
        action == _AdvanceAction.confirmChange) {
      await _openChangeDialog(item, action);
      return;
    }
    final channels = item.fundingSource.allowedChannels;
    final disbursers = _topUpDisbursers
        .where((actor) => actor.id != item.requesterUserId)
        .toList();
    final currentId = widget.currentUserId;
    final approving = action == _AdvanceAction.approve;
    int? disburserId = approving
        ? (disbursers.length == 1 ? disbursers.single.id : null)
        : item.advanceDisburserId;
    final recordedMethod = channels
        .where((value) => value.apiValue == item.advanceChannel)
        .firstOrNull;
    var channel = approving ? null : recordedMethod;
    String amountText = '';
    String reference = '';
    String reason = '';
    bool released = false;
    bool receiptConfirmed = false;
    final disburserName =
        item.advanceDisburserName ??
        disbursers
            .where((actor) => actor.id == item.advanceDisburserId)
            .firstOrNull
            ?.name ??
        'the disburser';
    bool saving = false;
    String? error;
    final formKey = GlobalKey<FormState>();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final needsDisburser = approving && disburserId == null;
          final assigning =
              approving && !needsDisburser && disburserId != currentId;
          final receiving = action == _AdvanceAction.receive;
          final correcting = action == _AdvanceAction.correct;
          final recordingRelease =
              action == _AdvanceAction.release ||
              (approving && !needsDisburser && !assigning);
          final choosingMethod =
              recordingRelease && (approving || recordedMethod == null);
          final amount = recordingRelease || receiving
              ? _exactMoneyInput(amountText)
              : _strictAmount(amountText);
          final releaseMatches =
              recordingRelease && amount == item.requestedAmount;
          final String? releaseAmountError =
              !recordingRelease || amountText.trim().isEmpty
              ? null
              : amount == null
              ? 'Enter a money amount with up to two decimal places.'
              : !releaseMatches
              ? 'Enter exactly ${_money(item.requestedAmount)}.'
              : null;
          final receiptMatches =
              receiving && amount != null && amount == item.advanceAmount;
          final discrepancy = receiving && amount != null && !receiptMatches;
          final useReference =
              channel != null &&
              channel != _PaymentChannel.floatCash &&
              channel != _PaymentChannel.schoolCash;
          final label = receiving
              ? discrepancy
                    ? 'Report discrepancy'
                    : 'Confirm receipt'
              : needsDisburser || assigning
              ? 'Assign disburser'
              : action.label;
          return PopScope(
            canPop: !saving,
            child: FinanceFormDialog(
              title: approving && !recordingRelease
                  ? 'Review requisition'
                  : action.label,
              subtitle: '${item.title} · ${item.id}',
              primaryLabel: saving ? 'Saving…' : label,
              secondaryLabel: 'Back',
              persistentActions: [
                if (approving && !saving) _rejectReviewButton(context, item),
              ],
              onPrimary:
                  saving ||
                      needsDisburser ||
                      (recordingRelease &&
                          (!releaseMatches || channel == null)) ||
                      (receiving &&
                          !discrepancy &&
                          !(receiptMatches && receiptConfirmed))
                  ? null
                  : () async {
                      if (saving || formKey.currentState?.validate() != true) {
                        return;
                      }
                      final endpoint = switch (action) {
                        _AdvanceAction.approve => 'approve',
                        _AdvanceAction.release => 'disburse',
                        _AdvanceAction.correct => 'resolve-advance',
                        _AdvanceAction.reportChange ||
                        _AdvanceAction.confirmChange => throw StateError(
                          'Use the change dialog.',
                        ),
                        _AdvanceAction.receive =>
                          discrepancy ? 'dispute-advance' : 'confirm-advance',
                      };
                      final disbursement = <String, dynamic>{
                        'disburserUserId': disburserId,
                        if (channel != null && !assigning)
                          'paymentChannel': channel!.apiValue,
                        if (recordingRelease || correcting) 'amount': amount,
                        if (useReference && !assigning)
                          'reference': reference.trim(),
                        'released': released && !assigning,
                        if (correcting) 'reason': reason.trim(),
                      };
                      final body = switch (action) {
                        _AdvanceAction.approve => <String, dynamic>{
                          'notes': reason.trim().isNotEmpty
                              ? reason.trim()
                              : assigning
                              ? 'Reviewed ${item.id} and assigned the disbursement.'
                              : 'Approved ${item.id} for ${_money(item.requestedAmount)}.',
                          'advance': disbursement,
                        },
                        _AdvanceAction.receive => <String, dynamic>{
                          'amount': amount,
                          if (discrepancy) 'reason': reason.trim(),
                        },
                        _ => disbursement,
                      };
                      update(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await _financeApi.post(
                          '/api/schools/${widget.customSchoolId}/finance/requisitions/$id/$endpoint',
                          body: body,
                        );
                        if (context.mounted) Navigator.pop(context);
                        await _loadFinanceWorkspace(showLoading: false);
                        if (mounted) {
                          _snack(switch (action) {
                            _AdvanceAction.approve when assigning =>
                              'Disbursement assigned. Approval completes when the money is released.',
                            _AdvanceAction.receive when discrepancy =>
                              'Discrepancy reported. Spending stays blocked until receipt is confirmed.',
                            _AdvanceAction.receive =>
                              'Receipt confirmed. You can record the actual spend.',
                            _AdvanceAction.correct =>
                              item.isSchoolFundsAdvance
                                  ? 'Correction recorded. The requester must confirm receipt.'
                                  : 'Correction recorded. You can record the actual spend.',
                            _ =>
                              'Approval and disbursement recorded. The requester must confirm receipt.',
                          });
                        }
                      } on FinanceApiException catch (failure) {
                        if (context.mounted) {
                          update(() {
                            error = failure.message;
                            saving = false;
                          });
                        }
                      }
                    },
              child: Form(
                key: formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (approving) ...[
                      _RequisitionApprovalReview(item),
                      const SizedBox(height: 16),
                      if (disbursers.isEmpty)
                        const Text('No eligible disburser is available.')
                      else if (disbursers.length == 1)
                        _InfoRow(
                          'Disburser',
                          disburserId == currentId
                              ? '${disbursers.single.name} (me)'
                              : disbursers.single.name,
                        )
                      else ...[
                        const _PurchaseLabel('Who will release the money?'),
                        DropdownButtonFormField<int>(
                          key: const ValueKey('advance-disburser'),
                          value: disburserId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            hintText: 'Select disburser',
                          ),
                          items: disbursers
                              .map(
                                (actor) => DropdownMenuItem(
                                  value: actor.id,
                                  child: Text(
                                    actor.id == currentId
                                        ? '${actor.name} (me)'
                                        : actor.name,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: saving
                              ? null
                              : (value) {
                                  if (value == disburserId) return;
                                  update(() {
                                    disburserId = value;
                                    amountText = '';
                                    channel = null;
                                    reference = '';
                                    released = false;
                                  });
                                },
                          validator: (value) =>
                              value == null ? 'Select a disburser.' : null,
                        ),
                      ],
                      if (assigning) ...[
                        const SizedBox(height: 12),
                        const Text(
                          'The disburser will choose the payment method and record the release.',
                        ),
                      ],
                    ] else ...[
                      _DialogSummary(
                        title: receiving || correcting
                            ? 'Recorded disbursement'
                            : 'Amount to release',
                        value: _money(
                          item.advanceAmount ?? item.requestedAmount,
                        ),
                        subtitle: receiving
                            ? 'From $disburserName'
                            : item.fundingSource.label,
                      ),
                      if (recordingRelease)
                        _InfoRow('Requested by', item.requestedBy),
                      if (!receiving && recordedMethod != null)
                        _InfoRow('Disbursement method', recordedMethod.label),
                    ],
                    if (choosingMethod) ...[
                      const SizedBox(height: 12),
                      const _PurchaseLabel('Disbursement method'),
                      DropdownButtonFormField<_PaymentChannel>(
                        key: const ValueKey('advance-payment-method'),
                        value: channel,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          hintText: 'Select payment method',
                        ),
                        items: channels
                            .map(
                              (value) => DropdownMenuItem(
                                value: value,
                                child: Text(value.label),
                              ),
                            )
                            .toList(),
                        onChanged: saving
                            ? null
                            : (value) {
                                if (value != null) {
                                  update(() {
                                    channel = value;
                                    reference = '';
                                    released = false;
                                  });
                                }
                              },
                      ),
                    ],
                    if (receiving ||
                        correcting ||
                        (recordingRelease && channel != null)) ...[
                      const SizedBox(height: 12),
                      if (correcting && item.advanceReportedAmount != null)
                        _InfoRow(
                          'Requester reported',
                          _money(item.advanceReportedAmount!),
                        ),
                      TextFormField(
                        key: ValueKey(
                          recordingRelease
                              ? 'advance-released-amount'
                              : 'advance-received-amount',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        readOnly: saving,
                        onChanged: (value) => update(() {
                          amountText = value;
                          receiptConfirmed = false;
                          released = false;
                        }),
                        decoration: InputDecoration(
                          labelText: recordingRelease
                              ? 'Amount actually released'
                              : correcting
                              ? 'Corrected amount released'
                              : 'Amount actually received',
                          prefixText: 'GH¢ ',
                          errorText:
                              receiving &&
                                  amountText.trim().isNotEmpty &&
                                  amount == null
                              ? 'Enter an amount with up to two decimal places.'
                              : releaseAmountError,
                          errorMaxLines: 2,
                          helperMaxLines: 2,
                          helperText: recordingRelease
                              ? releaseMatches
                                    ? 'Amount matches the request.'
                                    : 'Type the amount you released.'
                              : discrepancy
                              ? 'The amount differs. Report the discrepancy to the disburser.'
                              : null,
                          suffixIcon: releaseMatches || receiptMatches
                              ? const Icon(
                                  Icons.check_circle_outline,
                                  color: AppColors.green,
                                )
                              : null,
                        ),
                        validator: (_) => recordingRelease && !releaseMatches
                            ? 'Enter exactly ${_money(item.requestedAmount)}.'
                            : amount == null ||
                                  amount < 0 ||
                                  (correcting &&
                                      (amount == 0 ||
                                          amount > item.requestedAmount))
                            ? 'Enter a valid amount.'
                            : null,
                      ),
                    ],
                    if (receiving &&
                        !discrepancy &&
                        item.advanceAmount != null) ...[
                      const SizedBox(height: 12),
                      _ExactReceiptConfirmation(
                        key: const ValueKey('advance-receipt-confirmed'),
                        amount: item.advanceAmount!,
                        sender: disburserName,
                        value: receiptConfirmed,
                        onChanged: saving || !receiptMatches
                            ? null
                            : (value) => update(
                                () => receiptConfirmed = value == true,
                              ),
                      ),
                    ],
                    if (discrepancy || correcting) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const ValueKey('advance-action-reason'),
                        readOnly: saving,
                        minLines: 2,
                        maxLines: 4,
                        onChanged: (value) => reason = value,
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Add a note.'
                            : null,
                        decoration: InputDecoration(
                          labelText: discrepancy
                              ? 'What differed?'
                              : 'How was the discrepancy resolved?',
                        ),
                      ),
                    ],
                    if (useReference && (correcting || recordingRelease)) ...[
                      const SizedBox(height: 12),
                      KeyedSubtree(
                        key: ValueKey(channel),
                        child: TextFormField(
                          key: const ValueKey('advance-payment-reference'),
                          readOnly: saving,
                          maxLength: 120,
                          onChanged: (value) => reference = value,
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Enter the payment reference.'
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Payment reference',
                          ),
                        ),
                      ),
                    ],
                    if (correcting ||
                        (recordingRelease && channel != null)) ...[
                      FormField<bool>(
                        validator: (_) => released
                            ? null
                            : 'Confirm that the funds have been released.',
                        builder: (field) => CheckboxListTile(
                          key: const ValueKey('advance-release-confirmed'),
                          contentPadding: EdgeInsets.zero,
                          value: released,
                          onChanged:
                              saving || (recordingRelease && !releaseMatches)
                              ? null
                              : (value) => update(() {
                                  released = value == true;
                                  field.didChange(released);
                                }),
                          title: Text(
                            correcting
                                ? 'I confirm this is the total released after resolving the discrepancy.'
                                : 'I confirm I released exactly ${_money(item.requestedAmount)} to ${item.requestedBy}.',
                          ),
                          subtitle: field.errorText == null
                              ? null
                              : Text(
                                  field.errorText!,
                                  style: const TextStyle(color: AppColors.red),
                                ),
                        ),
                      ),
                    ],
                    if (approving)
                      _OptionalApprovalNote(
                        initialValue: reason,
                        onChanged: (value) => reason = value,
                      ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        error!,
                        style: const TextStyle(color: AppColors.red),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _approveRequisition(_RequisitionRecord item) async {
    if (!_canApproveFinance) {
      _snack('Your role cannot approve finance requests.');
      return;
    }
    if (item.serverId == null) {
      _snack(
        'This requisition cannot be approved because its server ID is missing.',
      );
      return;
    }
    if (!_isAssignedRequisitionApprover(item)) {
      _snack('Only the selected approver can approve this request.');
      return;
    }
    if (item.isSchoolFundsAdvance) {
      await _openAdvanceAction(item, _AdvanceAction.approve);
      return;
    }
    var approvalNote = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => FinanceFormDialog(
        title: 'Confirm requisition approval',
        subtitle: '${item.title} · ${item.id}',
        primaryLabel: 'Confirm approval',
        secondaryLabel: 'Cancel',
        persistentActions: [_rejectReviewButton(dialogContext, item)],
        width: 560,
        onPrimary: () => Navigator.pop(dialogContext, true),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _RequisitionApprovalReview(item),
            if (item.fundingSource == _FundingSource.pettyCash) ...[
              const SizedBox(height: 12),
              const Text(
                'Approval reserves this amount in the selected petty cash pocket.',
              ),
            ],
            _OptionalApprovalNote(onChanged: (value) => approvalNote = value),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/requisitions/${item.serverId}/approve',
        body: {
          'approvedAmount': item.requestedAmount,
          'notes': approvalNote.trim().isEmpty
              ? 'Approved ${item.id} for ${_money(item.requestedAmount)}.'
              : approvalNote.trim(),
        },
      ),
      successMessage: '${item.id} approved.',
    );
  }

  Widget _rejectReviewButton(BuildContext context, _RequisitionRecord item) =>
      TextButton(
        onPressed: () {
          Navigator.pop(context);
          _rejectRequisition(item);
        },
        child: const Text('Reject'),
      );

  Future<void> _rejectRequisition(_RequisitionRecord item) async {
    if (!_canApproveFinance) {
      _snack('Your role cannot reject finance requests.');
      return;
    }
    if (item.serverId == null) {
      _snack(
        'This requisition cannot be rejected because its server ID is missing.',
      );
      return;
    }
    if (!_isAssignedRequisitionApprover(item)) {
      _snack('Only the selected approver can decline this request.');
      return;
    }
    await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/requisitions/${item.serverId}/reject',
        body: {'note': 'Rejected from Expenses & Petty Cash'},
      ),
      successMessage: '${item.id} rejected.',
    );
  }

  Future<void> _cancelRequisition(
    _RequisitionRecord item, {
    bool revoke = false,
  }) async {
    final actionLabel = revoke
        ? item.status == _RequisitionStatus.awaitingRelease
              ? 'Revoke disbursement assignment'
              : 'Revoke approval'
        : 'Cancel requisition';
    if (item.status == _RequisitionStatus.fulfilled) {
      _snack('Fulfilled requisitions cannot be cancelled.');
      return;
    }
    if (item.serverId == null) {
      _snack(
        'This requisition cannot be cancelled because its server ID is missing.',
      );
      return;
    }
    var note = '';
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(actionLabel),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: TextFormField(
                minLines: 3,
                maxLines: 5,
                onChanged: (value) => note = value,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a reason.'
                    : null,
                decoration: InputDecoration(
                  labelText: 'Required note',
                  hintText: revoke
                      ? 'Why are you revoking this?'
                      : 'Why is this request being cancelled?',
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () {
                if (!(formKey.currentState?.validate() ?? false)) return;
                Navigator.pop(context, true);
              },
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/requisitions/${item.serverId}/${revoke ? 'revoke' : 'cancel'}',
        body: {'note': note.trim()},
      ),
      successMessage: revoke
          ? '${item.id} approval revoked.'
          : '${item.id} cancelled.',
    );
  }

  Future<void> _requestTopUp() async {
    if (_academicTermId == null) {
      _snack('The current academic term is still loading. Please try again.');
      return;
    }
    final hasPending = _topUps.any(
      (item) =>
          item.status == _TopUpStatus.pending ||
          item.status == _TopUpStatus.approved ||
          item.status == _TopUpStatus.disbursed ||
          item.status == _TopUpStatus.disputed ||
          item.status == _TopUpStatus.corrected,
    );
    if (hasPending) {
      _snack('There is already an open top-up cycle.');
      return;
    }
    if (_totalFloatBalance >= _settings.floatApprovedAmount) {
      _snack('Float is already full. Top-up request blocked.');
      return;
    }

    final eligibleApprovers = _topUpApprovers
        .where((actor) => actor.id != widget.currentUserId)
        .toList();
    if (eligibleApprovers.isEmpty) {
      await _showBlockingNotice(
        title: 'Independent approver required',
        message:
            'You cannot approve your own top-up request. Ask an administrator to assign another eligible approver before submitting it.',
        icon: Icons.admin_panel_settings_outlined,
      );
      return;
    }
    final maximum = _settings.floatApprovedAmount - _totalFloatBalance;
    var amountText = maximum.toStringAsFixed(2);
    var note = '';
    int? approverId;
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Request petty-cash top-up'),
          scrollable: true,
          content: SizedBox(
            width: 480,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _InlineNotice(
                    icon: Icons.people_outline,
                    color: AppColors.blue,
                    text:
                        'For separation of duties, the requester cannot approve their own top-up. Select another authorised person.',
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    initialValue: amountText,
                    keyboardType: TextInputType.number,
                    onChanged: (v) => amountText = v,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (text) {
                      final amount = _strictAmount(text ?? '');
                      if (amount == null || amount <= 0) {
                        return 'Enter an amount greater than zero.';
                      }
                      return amount > maximum
                          ? 'Maximum available top-up is ${_money(maximum)}.'
                          : null;
                    },
                    decoration: const InputDecoration(
                      labelText: 'Amount requested',
                      prefixText: 'GH¢ ',
                    ),
                  ),
                  const SizedBox(height: 12),
                  ApproverFormField<int>(
                    key: const ValueKey('top-up-request-approver'),
                    value: approverId,
                    decoration: const InputDecoration(
                      labelText: 'Approver',
                      helperText: 'Choose someone other than yourself.',
                    ),
                    options: eligibleApprovers
                        .map(
                          (a) => ApproverOption(
                            value: a.id,
                            name: a.name,
                            role: a.role,
                          ),
                        )
                        .toList(),
                    validator: (value) {
                      if (value == null) {
                        return 'Select the approver for this top-up.';
                      }
                      if (value == widget.currentUserId) {
                        return 'You cannot approve your own top-up request.';
                      }
                      return null;
                    },
                    onChanged: (v) => setDialogState(() => approverId = v),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    minLines: 2,
                    maxLines: 3,
                    onChanged: (v) => note = v,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Add a request note.'
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Request note',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'The selected approver will be notified. Money is added only after disbursement and requester confirmation.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: _primaryButtonStyle(),
              onPressed: () {
                if (!(formKey.currentState?.validate() ?? false)) return;
                Navigator.pop(context, true);
              },
              child: const Text('Review request'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final amount = _parseAmount(amountText);
    final approver = eligibleApprovers.firstWhere((a) => a.id == approverId);
    final finalConfirmation = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm top-up request'),
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ReadOnlyRow('Requested amount', _money(amount)),
              _ReadOnlyRow('Approver', approver.name),
              _ReadOnlyRow('Requester', widget.recordedBy ?? 'Current user'),
              _ReadOnlyRow('Note', note.trim()),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Back'),
          ),
          FilledButton(
            style: _primaryButtonStyle(),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit request'),
          ),
        ],
      ),
    );
    if (finalConfirmation != true || !mounted) return;

    await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/top-ups',
        body: {
          'academicTermId': _academicTermId,
          'destinationPocket': 'CASH',
          'requestedAmount': amount,
          'approverUserId': approverId,
          'notes': note.trim(),
        },
      ),
      successMessage: 'Top-up request created for ${_money(amount)}.',
    );
  }

  Future<void> _approveTopUp(_TopUpRequest item) async {
    if (!_canApproveFinance) {
      _snack('Your role cannot approve top-up requests.');
      return;
    }
    if (item.serverId == null) {
      _snack(
        'This top-up cannot be approved because its server ID is missing.',
      );
      return;
    }
    if (_topUpDisbursers.isEmpty) {
      _snack('No eligible disburser is available.');
      return;
    }
    int? disburserId;
    var note = '';
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Approve top-up request'),
          content: SizedBox(
            width: 460,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ReadOnlyRow(
                    'Requested amount',
                    _money(item.requestedAmount),
                  ),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    key: const ValueKey('top-up-approval-disburser'),
                    value: disburserId,
                    decoration: const InputDecoration(labelText: 'Disburser'),
                    items: _topUpDisbursers
                        .map(
                          (a) => DropdownMenuItem(
                            value: a.id,
                            child: Text(
                              '${a.name} · ${displayRoleName(a.role)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) => value == null
                        ? 'Select the person who will disburse the funds.'
                        : null,
                    onChanged: (v) => setDialogState(() => disburserId = v),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('top-up-approval-note'),
                    minLines: 2,
                    maxLines: 3,
                    onChanged: (v) => note = v,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Add an approval note.'
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Approval note',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: _primaryButtonStyle(),
              onPressed: () {
                if (!(formKey.currentState?.validate() ?? false)) return;
                Navigator.pop(context, true);
              },
              child: const Text('Approve'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/top-ups/${item.serverId}/approve',
        body: {'disburserUserId': disburserId, 'notes': note.trim()},
      ),
      successMessage: '${item.requestId} approved.',
    );
  }

  Future<void> _declineTopUp(_TopUpRequest item) async {
    if (item.serverId == null) {
      _snack(
        'This top-up cannot be declined because its server ID is missing.',
      );
      return;
    }

    var reason = '';
    String? errorMessage;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Decline top-up request?'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayPublicIds(
                    '${item.requestId} requests ${_money(item.requestedAmount)}.',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Declining closes this request without changing the petty-cash balance.',
                  style: TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 16),
                TextField(
                  minLines: 3,
                  maxLines: 4,
                  onChanged: (value) {
                    reason = value;
                    if (errorMessage != null && reason.trim().isNotEmpty) {
                      setDialogState(() => errorMessage = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Reason for declining',
                    hintText: 'Explain why this top-up cannot be approved',
                    errorText: errorMessage,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (reason.trim().isEmpty) {
                  setDialogState(
                    () => errorMessage = 'Enter a reason for declining.',
                  );
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              child: const Text('Decline request'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/top-ups/${item.serverId}/decline',
        body: {'note': reason.trim()},
      ),
      successMessage: '${item.requestId} declined.',
    );
  }

  Future<void> _reassignTopUpDisburser(_TopUpRequest item) async {
    if (item.serverId == null || _topUpDisbursers.isEmpty) return;
    int? disburserId;
    var note = '';
    String? error;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Reassign disburser'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  value: disburserId,
                  decoration: const InputDecoration(labelText: 'New disburser'),
                  items: _topUpDisbursers
                      .map(
                        (actor) => DropdownMenuItem(
                          value: actor.id,
                          child: Text(
                            '${actor.name} · ${displayRoleName(actor.role)}',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setDialogState(() {
                    disburserId = value;
                    if (disburserId != null && note.trim().isNotEmpty) {
                      error = null;
                    }
                  }),
                ),
                const SizedBox(height: 12),
                TextField(
                  minLines: 3,
                  maxLines: 4,
                  onChanged: (value) {
                    note = value;
                    if (error != null &&
                        disburserId != null &&
                        note.trim().isNotEmpty) {
                      setDialogState(() => error = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Reason for reassignment',
                    errorText: error,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: _primaryButtonStyle(),
              onPressed: () {
                if (disburserId == null || note.trim().isEmpty) {
                  setDialogState(
                    () => error = 'Select a disburser and enter a reason.',
                  );
                  return;
                }
                Navigator.pop(context, true);
              },
              child: const Text('Reassign'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/top-ups/${item.serverId}/reassign-disburser',
        body: {'disburserUserId': disburserId, 'note': note.trim()},
      ),
      successMessage: '${item.requestId} reassigned.',
    );
  }

  void _openDisburseTopUpDialog(_TopUpRequest item, {bool correction = false}) {
    final approvedAmount = item.approvedAmount;
    if (approvedAmount == null || item.serverId == null) {
      _snack('This top-up is not ready for disbursement.');
      return;
    }
    final requestDate = DateTime(
      item.requestedAt.year,
      item.requestedAt.month,
      item.requestedAt.day,
    );
    var selectedDate = DateTime.now();
    var reference = '';
    var notes = '';
    final cashController = TextEditingController(
      text: approvedAmount.toStringAsFixed(2),
    );
    final momoController = TextEditingController(text: '0');
    var wallet = _settings.momoWalletNumber;
    int? selectedReceiverId;
    final formKey = GlobalKey<FormState>();
    final dialog = showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final cash = _strictAmount(cashController.text);
          final momo = _strictAmount(momoController.text);
          final total = cash == null || momo == null ? null : cash + momo;
          final splitMismatch =
              total != null && (total - approvedAmount).abs() > .009;

          return FinanceFormDialog(
            title: correction
                ? 'Record corrected disbursement'
                : 'Record disbursement',
            subtitle: correction
                ? 'Record the allocation after the problem was corrected.'
                : 'Issue the exact amount approved for this top-up.',
            primaryLabel: correction
                ? 'Save correction'
                : 'Confirm disbursement',
            width: 620,
            onPrimary: () async {
              if (formKey.currentState?.validate() != true || splitMismatch) {
                return;
              }
              final cash = _parseAmount(cashController.text);
              final momo = _parseAmount(momoController.text);
              Navigator.pop(dialogContext);
              await _runFinanceMutation(
                request: () => _financeApi.post(
                  '/api/schools/${widget.customSchoolId}/finance/top-ups/${item.serverId}/${correction ? 'correct' : 'disburse'}',
                  body: {
                    'cashAmount': cash,
                    'momoAmount': momo,
                    'receiverUserId': selectedReceiverId,
                    'momoWalletNumber': wallet.trim(),
                    'disbursementDate': selectedDate
                        .toIso8601String()
                        .split('T')
                        .first,
                    'reference': reference.trim(),
                    'notes': notes.trim(),
                  },
                ),
                successMessage:
                    '${_money(approvedAmount)} disbursed. Awaiting recipient confirmation.',
              );
            },
            child: Form(
              key: formKey,
              child: Column(
                children: [
                  _DialogSummary(
                    title: 'Amount to disburse',
                    value: _money(approvedAmount),
                    subtitle: item.requestId,
                    color: AppColors.blue,
                  ),
                  const SizedBox(height: 14),
                  _FormSection(
                    title: 'Disbursement record',
                    child: Column(
                      children: [
                        DropdownButtonFormField<int>(
                          value: selectedReceiverId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Select receiver of funds',
                            errorMaxLines: 2,
                          ),
                          items: item.requesterUserId == null
                              ? const []
                              : [
                                  DropdownMenuItem(
                                    value: item.requesterUserId,
                                    child: Text(
                                      '${item.receiver ?? item.requester} · Requester',
                                    ),
                                  ),
                                ],
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          validator: (value) => value != item.requesterUserId
                              ? 'Confirm the requester as the receiver of funds.'
                              : null,
                          onChanged: (value) =>
                              setDialogState(() => selectedReceiverId = value),
                        ),
                        const SizedBox(height: 12),
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: dialogContext,
                              initialDate: selectedDate,
                              firstDate: requestDate,
                              lastDate: DateTime.now(),
                            );
                            if (picked != null) {
                              setDialogState(() => selectedDate = picked);
                            }
                          },
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Disbursement date',
                              suffixIcon: Icon(Icons.calendar_today_outlined),
                            ),
                            child: Text(_date(selectedDate)),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _TwoFields(
                          left: TextFormField(
                            key: const ValueKey('disbursement-cash-amount'),
                            controller: cashController,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setDialogState(() {}),
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            validator: (text) {
                              final value = _strictAmount(text ?? '');
                              return value == null || value < 0
                                  ? 'Enter zero or a valid amount.'
                                  : null;
                            },
                            decoration: const InputDecoration(
                              labelText: 'Cash amount',
                              prefixText: 'GH¢ ',
                              errorMaxLines: 2,
                            ),
                          ),
                          right: TextFormField(
                            key: const ValueKey('disbursement-momo-amount'),
                            controller: momoController,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setDialogState(() {}),
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            validator: (text) =>
                                _strictAmount(text ?? '') == null
                                ? 'Enter zero or a valid amount.'
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'MoMo amount',
                              prefixText: 'GH¢ ',
                              errorMaxLines: 2,
                            ),
                          ),
                        ),
                        if (splitMismatch) ...[
                          const SizedBox(height: 8),
                          _InlineNotice(
                            icon: Icons.error_outline,
                            color: AppColors.red,
                            text:
                                'Cash and MoMo must total ${_money(approvedAmount)}. Entered total ${_money(total)}.',
                          ),
                        ],
                        if (_parseAmount(momoController.text) > 0) ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const ValueKey('disbursement-momo-wallet'),
                            initialValue: wallet,
                            onChanged: (v) => wallet = v,
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? 'Enter the MoMo wallet number.'
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'MoMo wallet number',
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey('disbursement-reference'),
                          onChanged: (value) => reference = value,
                          decoration: const InputDecoration(
                            labelText: 'Payment reference (optional)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey('disbursement-note'),
                          onChanged: (value) => notes = value,
                          minLines: 2,
                          maxLines: 3,
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Add a disbursement note.'
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Disbursement note',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    unawaited(
      dialog.whenComplete(() {
        // The dialog future can complete while its exit frame is still using
        // the text fields. Dispose after that frame has been removed.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          cashController.dispose();
          momoController.dispose();
        });
      }),
    );
  }

  void _openConfirmTopUpDialog(_TopUpRequest item) {
    final id = item.serverId;
    final expectedCash = item.cashAmount ?? 0.0;
    final expectedMomo = item.momoAmount ?? 0.0;
    if (id == null || item.approvedAmount == null) {
      _snack('This top-up is not ready for confirmation.');
      return;
    }
    final canReportProblem =
        item.status == _TopUpStatus.disbursed ||
        item.status == _TopUpStatus.corrected;
    var cashInput = '';
    var momoInput = '';
    var note = '';
    String? noteError;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final cash = _exactMoneyInput(cashInput);
          final momo = _exactMoneyInput(momoInput);
          final matches = cash == expectedCash && momo == expectedMomo;

          Widget amountField({
            required String channel,
            required String input,
            required double? entered,
            required double expected,
            required ValueChanged<String> onChanged,
          }) {
            final matched = entered == expected;
            final expectedLabel = 'Recorded amount ${_money(expected)}';
            return TextField(
              key: ValueKey('top-up-received-$channel'),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: onChanged,
              decoration: InputDecoration(
                labelText: '$channel received',
                prefixText: 'GH¢ ',
                helperText: expectedLabel,
                helperMaxLines: 2,
                errorText: input.trim().isEmpty || matched
                    ? null
                    : entered == null
                    ? 'Enter a valid amount with up to two decimal places.'
                    : 'Must match ${_money(expected)}.',
                errorMaxLines: 2,
                suffixIcon: matched
                    ? const Icon(
                        Icons.check_circle_outline,
                        color: AppColors.green,
                      )
                    : null,
              ),
            );
          }

          return FinanceFormDialog(
            title: 'Confirm amount received',
            subtitle:
                'Enter what you received in Cash and MoMo. Enter zero for any method you did not receive.',
            primaryLabel: 'Confirm received',
            width: 500,
            persistentActions: [
              if (canReportProblem)
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _topUpNoteAction(
                      item,
                      'report-problem',
                      'Report a problem',
                      'Describe what was wrong with the cash, MoMo amount, or wallet.',
                    );
                  },
                  child: const Text('Report a problem'),
                ),
            ],
            onPrimary: !matches
                ? null
                : () async {
                    if (note.trim().isEmpty) {
                      setDialogState(
                        () => noteError = 'Add a confirmation note.',
                      );
                      return;
                    }
                    Navigator.pop(dialogContext);
                    final saved = await _runFinanceMutation(
                      request: () => _financeApi.post(
                        '/api/schools/${widget.customSchoolId}/finance/top-ups/$id/confirm',
                        body: {
                          'cashAmount': cash,
                          'momoAmount': momo,
                          'momoWalletNumber': item.momoWalletNumber,
                          'notes': note.trim(),
                        },
                      ),
                      successMessage: 'Top-up confirmed and float restored.',
                    );
                    if (saved && mounted) {
                      setState(() {
                        _selectedTopUp = null;
                        _financeLedgerPage = _FinanceLedgerPage.topUps;
                      });
                    }
                  },
            child: Column(
              children: [
                _DialogSummary(
                  title: 'Recorded disbursement',
                  value: _money(expectedCash + expectedMomo),
                  subtitle: item.requestId,
                  color: AppColors.blue,
                ),
                const SizedBox(height: 14),
                _FormSection(
                  title: 'Recipient confirmation',
                  child: Column(
                    children: [
                      amountField(
                        channel: 'Cash',
                        input: cashInput,
                        entered: cash,
                        expected: expectedCash,
                        onChanged: (value) =>
                            setDialogState(() => cashInput = value),
                      ),
                      const SizedBox(height: 12),
                      amountField(
                        channel: 'MoMo',
                        input: momoInput,
                        entered: momo,
                        expected: expectedMomo,
                        onChanged: (value) =>
                            setDialogState(() => momoInput = value),
                      ),
                      if (item.momoWalletNumber != null)
                        _ReadOnlyRow('MoMo wallet', item.momoWalletNumber!),
                      const SizedBox(height: 12),
                      TextField(
                        minLines: 2,
                        maxLines: 3,
                        onChanged: (value) {
                          note = value;
                          if (noteError != null && note.trim().isNotEmpty) {
                            setDialogState(() => noteError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Confirmation note',
                          errorText: noteError,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _topUpNoteAction(
    _TopUpRequest item,
    String action,
    String title,
    String prompt,
  ) async {
    if (item.serverId == null) return;
    var note = '';
    String? error;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 440,
            child: TextField(
              minLines: 3,
              maxLines: 5,
              onChanged: (v) {
                note = v;
                if (error != null && note.trim().isNotEmpty) {
                  setDialogState(() => error = null);
                }
              },
              decoration: InputDecoration(
                labelText: 'Required note',
                hintText: prompt,
                errorText: error,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Back'),
            ),
            FilledButton(
              style: action == 'report-problem'
                  ? FilledButton.styleFrom(backgroundColor: AppColors.red)
                  : _primaryButtonStyle(),
              onPressed: () {
                if (note.trim().isEmpty) {
                  setDialogState(() => error = 'A note is required.');
                  return;
                }
                Navigator.pop(context, true);
              },
              child: Text(title),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/top-ups/${item.serverId}/$action',
        body: {'note': note.trim()},
      ),
      successMessage: '$title recorded.',
    );
  }

  void _openTransferDetailDialog(_PocketTransfer item) {
    showDialog<void>(
      context: context,
      builder: (context) => FinanceFormDialog(
        title: 'Pocket transfer ${item.id}',
        subtitle: 'This movement is separate from expenses and income.',
        primaryLabel: 'Close',
        width: 520,
        onPrimary: () => Navigator.pop(context),
        child: Column(
          children: [
            _DialogSummary(
              title: '${item.fromPocket} to ${item.toPocket}',
              value: _money(item.amount),
              subtitle: _date(item.date),
              color: _green,
            ),
            const SizedBox(height: 14),
            _FormSection(
              title: 'Transfer details',
              child: Column(
                children: [
                  _ReadOnlyRow('Reference', item.reference),
                  _ReadOnlyRow('Transfer fee', _money(item.fee)),
                  _ReadOnlyRow(
                    'Float impact',
                    item.fee == 0
                        ? 'No change to the total float'
                        : '${_money(item.fee)} deducted as a transfer fee',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openPocketTransferDialog() {
    final amount = TextEditingController();
    final fee = TextEditingController(text: '0');
    final reference = TextEditingController();
    bool momoToCash = true;
    final formKey = GlobalKey<FormState>();
    String? formError;
    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final charge = _parseAmount(fee.text);
          final fromPocket = momoToCash ? 'MoMo' : 'Cash';
          final toPocket = momoToCash ? 'Cash' : 'MoMo';
          final totalAfter = _totalFloatBalance - charge;
          return FinanceFormDialog(
            title: 'Pocket transfer',
            subtitle:
                'Move money between float pockets without recording income.',
            primaryLabel: 'Record transfer',
            onPrimary: () async {
              setDialogState(() => formError = null);
              if (!(formKey.currentState?.validate() ?? false)) return;
              final moved = _parseAmount(amount.text);
              final charge = _parseAmount(fee.text);
              final termId = _academicTermId;
              if (termId == null) {
                setDialogState(
                  () => formError =
                      'The current academic term is not available. Refresh and try again.',
                );
                return;
              }
              final cashAfter = momoToCash
                  ? _cashBalance + moved
                  : _cashBalance - moved - charge;
              final momoAfter = momoToCash
                  ? _momoBalance - moved - charge
                  : _momoBalance + moved;
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (confirmationContext) => FinanceFormDialog(
                  title: 'Confirm pocket transfer',
                  subtitle: 'Confirm the movement before it is recorded.',
                  primaryLabel: 'Confirm transfer',
                  secondaryLabel: 'Back',
                  width: 520,
                  onPrimary: () => Navigator.pop(confirmationContext, true),
                  child: Column(
                    children: [
                      _DialogSummary(
                        title: '$fromPocket to $toPocket',
                        value: _money(moved),
                        subtitle: charge == 0
                            ? 'No transfer fee'
                            : '${_money(charge)} transfer fee',
                        color: AppColors.green,
                      ),
                      const SizedBox(height: 14),
                      _FormSection(
                        title: 'Balances after transfer',
                        child: Column(
                          children: [
                            _InfoRow('Cash pocket', _money(cashAfter)),
                            _InfoRow('MoMo pocket', _money(momoAfter)),
                            _InfoRow(
                              'Total float',
                              _money(cashAfter + momoAfter),
                            ),
                            if (reference.text.trim().isNotEmpty)
                              _InfoRow('Reference', reference.text.trim()),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      const _InlineNotice(
                        icon: Icons.verified_outlined,
                        color: AppColors.blue,
                        text:
                            'I confirm that this transfer direction and amount are correct.',
                      ),
                    ],
                  ),
                ),
              );
              if (confirmed != true || !context.mounted) return;
              final saved = await _runFinanceMutation(
                request: () => _financeApi.post(
                  '/api/schools/${widget.customSchoolId}/finance/pocket-transfers',
                  body: {
                    'academicTermId': termId,
                    'sourcePocket': momoToCash ? 'MOMO' : 'CASH',
                    'destinationPocket': momoToCash ? 'CASH' : 'MOMO',
                    'amount': moved,
                    'feeAmount': charge,
                    'reference': reference.text.trim().isEmpty
                        ? 'Manual transfer'
                        : reference.text.trim(),
                    'notes': '',
                    'transactionDate': DateTime.now()
                        .toIso8601String()
                        .split('T')
                        .first,
                  },
                ),
                successMessage: 'Pocket transfer recorded.',
              );
              if (saved && context.mounted) Navigator.pop(context);
            },
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (formError != null) ...[
                    _InlineNotice(
                      icon: Icons.error_outline,
                      color: AppColors.red,
                      text: formError!,
                    ),
                    const SizedBox(height: 14),
                  ],
                  const Text(
                    'Direction',
                    style: TextStyle(
                      color: AppColors.text,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxWidth < 560;
                      return compact
                          ? Column(
                              children: [
                                _TransferDirectionChoice(
                                  selected: momoToCash,
                                  title: 'Cash-Out',
                                  subtitle: 'MoMo to cash',
                                  icon: Icons.south_west_rounded,
                                  onTap: () =>
                                      setDialogState(() => momoToCash = true),
                                ),
                                const SizedBox(height: 10),
                                _TransferDirectionChoice(
                                  selected: !momoToCash,
                                  title: 'Cash-In',
                                  subtitle: 'Cash to MoMo',
                                  icon: Icons.north_east_rounded,
                                  onTap: () =>
                                      setDialogState(() => momoToCash = false),
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                Expanded(
                                  child: _TransferDirectionChoice(
                                    selected: momoToCash,
                                    title: 'Cash-Out',
                                    subtitle: 'MoMo to cash',
                                    icon: Icons.south_west_rounded,
                                    onTap: () =>
                                        setDialogState(() => momoToCash = true),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _TransferDirectionChoice(
                                    selected: !momoToCash,
                                    title: 'Cash-In',
                                    subtitle: 'Cash to MoMo',
                                    icon: Icons.north_east_rounded,
                                    onTap: () => setDialogState(
                                      () => momoToCash = false,
                                    ),
                                  ),
                                ),
                              ],
                            );
                    },
                  ),
                  const SizedBox(height: 22),
                  TextFormField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setDialogState(() {}),
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (text) {
                      final moved = _strictAmount(text ?? '');
                      final charge = _strictAmount(fee.text);
                      if (moved == null || moved <= 0) {
                        return 'Enter an amount greater than zero.';
                      }
                      if (charge == null || charge < 0) return null;
                      final available = momoToCash
                          ? _momoAvailable
                          : _cashAvailable;
                      if (moved + charge > available) {
                        return '${momoToCash ? 'MoMo' : 'Cash'} has only ${_money(available)} available, including the fee.';
                      }
                      return null;
                    },
                    decoration: const InputDecoration(
                      labelText: 'Amount (GHS)',
                      prefixText: 'GH¢ ',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: reference,
                    decoration: const InputDecoration(
                      labelText: 'Reference',
                      hintText: 'Agent receipt or deposit slip',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: fee,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setDialogState(() {}),
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (text) {
                      final charge = _strictAmount(text ?? '');
                      if (charge == null || charge < 0) {
                        return 'Enter zero or a valid fee amount.';
                      }
                      return null;
                    },
                    decoration: const InputDecoration(
                      labelText: 'Transfer fee (GHS)',
                      helperText:
                          'Enter the agent or wallet charge. Keep GH¢0 when there is no fee.',
                      prefixText: 'GH¢ ',
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFA),
                      border: Border.all(color: AppColors.border),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        _TransferSummaryRow(
                          label: 'Transfer route',
                          value: '$fromPocket to $toPocket',
                        ),
                        const Divider(height: 20),
                        _TransferSummaryRow(
                          label: 'Fee to record',
                          value: _money(charge),
                        ),
                        const Divider(height: 20),
                        _TransferSummaryRow(
                          label: 'Total float after',
                          value: _money(totalAfter < 0 ? 0 : totalAfter),
                          emphasize: true,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openRefundDialog(_ExpenseRecord item) {
    final formKey = GlobalKey<FormState>();
    var amountInput = '';
    var reference = '';
    var reason = '';
    var receivedDate = DateTime.now();
    String? paymentMethod;
    var received = false;
    var saving = false;
    String? formError;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => FinanceFormDialog(
          title: 'Record refund received',
          subtitle: '${item.expenseId} · ${item.description}',
          primaryLabel: saving ? 'Recording…' : 'Record refund',
          onPrimary: saving
              ? null
              : () async {
                  if (saving || formKey.currentState?.validate() != true) {
                    return;
                  }
                  final termId = _academicTermId;
                  final transactionId = item.serverId;
                  if (termId == null || transactionId == null) {
                    setDialogState(
                      () => formError =
                          'The expense or current term could not be loaded. Refresh and try again.',
                    );
                    return;
                  }
                  setDialogState(() {
                    saving = true;
                    formError = null;
                  });
                  final saved = await _runFinanceMutation(
                    request: () => _financeApi.post(
                      '/api/schools/${widget.customSchoolId}/finance/transactions/$transactionId/refunds',
                      body: {
                        'academicTermId': termId,
                        'amount': _exactMoneyInput(amountInput),
                        'reason': reason.trim(),
                        'transactionDate': receivedDate
                            .toIso8601String()
                            .split('T')
                            .first,
                        'reference': reference.trim(),
                        'paymentMethod': paymentMethod,
                        'receiptConfirmed': received,
                      },
                    ),
                    successMessage: 'Refund recorded in School funds.',
                  );
                  if (saved) {
                    if (mounted &&
                        _financeLedgerPage == _FinanceLedgerPage.refunds) {
                      await _loadRefundRegister();
                    }
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  } else if (dialogContext.mounted) {
                    setDialogState(() => saving = false);
                  }
                },
          child: Form(
            key: formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'This refund will be recorded in School funds.',
                  style: TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('expense-refund-amount'),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  readOnly: saving,
                  onChanged: (value) => amountInput = value,
                  validator: (value) {
                    final amount = _exactMoneyInput(value ?? '');
                    if (amount == null || amount <= 0) {
                      return 'Enter the amount received, up to two decimal places.';
                    }
                    if (amount > item.refundableAmount) {
                      return 'The remaining refundable amount is ${_money(item.refundableAmount)}.';
                    }
                    return null;
                  },
                  decoration: InputDecoration(
                    labelText: 'Amount received',
                    prefixText: 'GH¢ ',
                    helperText:
                        'Up to ${_money(item.refundableAmount)} refundable',
                    errorMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 12),
                _DateFilterButton(
                  label: 'Date received',
                  date: receivedDate,
                  onPressed: () async {
                    if (saving) return;
                    final selected = await showDatePicker(
                      context: context,
                      initialDate: receivedDate,
                      firstDate: item.transactionDate,
                      lastDate: DateTime.now(),
                    );
                    if (selected != null && context.mounted) {
                      setDialogState(() => receivedDate = selected);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const ValueKey('expense-refund-method'),
                  value: paymentMethod,
                  isExpanded: true,
                  items: _refundPaymentMethods.entries
                      .map(
                        (method) => DropdownMenuItem(
                          value: method.key,
                          child: Text(method.value),
                        ),
                      )
                      .toList(),
                  onChanged: saving ? null : (value) => paymentMethod = value,
                  validator: (value) => value == null
                      ? 'Select how the refund was received.'
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'How the refund was received',
                    errorMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  readOnly: saving,
                  onChanged: (value) => reference = value,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter the receipt or payment reference.'
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Receipt reference',
                    hintText: 'Receipt number or transaction ID',
                    errorMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  readOnly: saving,
                  onChanged: (value) => reason = value,
                  minLines: 2,
                  maxLines: 3,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter the reason for the refund.'
                      : null,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
                const SizedBox(height: 8),
                FormField<bool>(
                  initialValue: false,
                  validator: (value) => value == true
                      ? null
                      : 'Confirm the school has received the refund.',
                  builder: (field) => CheckboxListTile(
                    key: const ValueKey('expense-refund-receipt-confirmation'),
                    contentPadding: EdgeInsets.zero,
                    value: field.value ?? false,
                    onChanged: saving
                        ? null
                        : (value) {
                            received = value ?? false;
                            field.didChange(received);
                          },
                    title: const Text(
                      'I confirm the school has received this refund and has access to the money.',
                    ),
                    subtitle: field.errorText == null
                        ? null
                        : Text(
                            field.errorText!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                ),
                if (formError != null)
                  _InlineNotice(
                    icon: Icons.error_outline,
                    color: AppColors.red,
                    text: formError!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openExpenseReversalDialog(_ExpenseRecord item) async {
    if (!_canRequestExpenseReversal(item)) return;
    final approvers = _topUpApprovers
        .where((actor) => actor.id != widget.currentUserId)
        .map(
          (actor) => ApproverOption(
            value: actor.id,
            name: actor.name,
            role: actor.role,
          ),
        )
        .toList();
    if (approvers.isEmpty) {
      _snack('No independent expense-reversal approver is available.');
      return;
    }
    final pocket = item.channel == _PaymentChannel.floatMomo ? 'MoMo' : 'Cash';
    final effect = item.source == _ExpenseSource.pettyCash
        ? 'If approved, this amount returns to the $pocket pocket.'
        : 'If approved, this amount is removed from school expense totals.';
    _ExpenseReversalReason? reasonType;
    var reason = '';
    int? approverId;
    var saving = false;
    final formKey = GlobalKey<FormState>();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => FinanceFormDialog(
          title: 'Request expense reversal',
          subtitle: item.description,
          primaryLabel: saving ? 'Sending…' : 'Send for approval',
          primaryKey: const ValueKey('submit-expense-reversal'),
          width: 540,
          onPrimary: saving
              ? null
              : () async {
                  if (saving || formKey.currentState?.validate() != true) {
                    return;
                  }

                  setDialogState(() => saving = true);
                  final saved = await _runFinanceMutation(
                    request: () => _financeApi.post(
                      '/api/schools/${widget.customSchoolId}/finance/transactions/${item.serverId}/reversals',
                      body: {
                        'reasonCode': reasonType!.code,
                        'reason': reason.trim(),
                        'approverUserId': approverId,
                      },
                    ),
                    successMessage: 'Expense reversal submitted for approval.',
                  );
                  if (!dialogContext.mounted) return;
                  if (saved) {
                    Navigator.pop(dialogContext);
                  } else {
                    setDialogState(() => saving = false);
                  }
                },
          child: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DialogSummary(
                  title: 'Full amount to reverse',
                  value: _money(item.amount),
                  subtitle:
                      '${item.expenseId} · ${item.source.label} · ${item.channel.label}',
                  color: AppColors.blue,
                ),
                const SizedBox(height: 10),
                Text(effect),
                const SizedBox(height: 4),
                const Text(
                  'If you returned an item, use Record refund once the supplier pays the school back.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<_ExpenseReversalReason>(
                  key: const ValueKey('expense-reversal-error-type'),
                  value: reasonType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Recording error type *',
                    hintText: 'Select an error type',
                  ),
                  items: _ExpenseReversalReason.values
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(value.label),
                        ),
                      )
                      .toList(),
                  validator: (value) =>
                      value == null ? 'Select an error type.' : null,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  onChanged: saving ? null : (value) => reasonType = value,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  minLines: 2,
                  maxLines: 4,
                  readOnly: saving,
                  onChanged: (value) => reason = value,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) => (value?.trim().length ?? 0) < 10
                      ? 'Explain the error in at least 10 characters.'
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Reason for reversal *',
                    hintText: 'Describe the error and how you verified it.',
                    errorMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 12),
                ApproverFormField<int>(
                  key: const ValueKey('expense-reversal-approver'),
                  value: approverId,
                  decoration: const InputDecoration(
                    labelText: 'Independent approver *',
                    hintText: 'Select approver',
                  ),
                  options: approvers,
                  validator: (value) =>
                      value == null ? 'Select an independent approver.' : null,
                  onChanged: saving
                      ? null
                      : (value) => setDialogState(() => approverId = value),
                ),
                const SizedBox(height: 4),
                FormField<bool>(
                  initialValue: false,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) =>
                      value == true ? null : 'Confirm the full reversal.',
                  builder: (field) => CheckboxListTile(
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    value: field.value ?? false,
                    onChanged: saving ? null : field.didChange,
                    title: const Text(
                      'I confirm this expense was recorded in error, and I want to reverse the entire amount.',
                    ),
                    subtitle: field.errorText == null
                        ? null
                        : Text(
                            field.errorText!,
                            style: const TextStyle(color: AppColors.red),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _decideExpenseReversal(
    _ExpenseReversal reversal,
    String action,
  ) async {
    final note = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var affirmed = action != 'approve';
    final title = switch (action) {
      'approve' => 'Approve expense reversal',
      'decline' => 'Decline expense reversal',
      _ => 'Cancel expense reversal',
    };
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 500,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DialogSummary(
                    title: reversal.reference,
                    value: _money(reversal.amount),
                    subtitle:
                        '${reversal.reasonLabel} · requested by ${reversal.requester}',
                    color: action == 'approve'
                        ? AppColors.red
                        : AppColors.amber,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    key: ValueKey('expense-reversal-$action-note'),
                    controller: note,
                    minLines: 2,
                    maxLines: 4,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a decision note.'
                        : null,
                    decoration: InputDecoration(
                      labelText: action == 'approve'
                          ? 'Approval note *'
                          : 'Reason *',
                    ),
                  ),
                  if (action == 'approve') ...[
                    const SizedBox(height: 10),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: affirmed,
                      onChanged: (value) =>
                          setDialogState(() => affirmed = value ?? false),
                      title: Text(
                        'I confirm the original expense is erroneous and approve a full reversal of ${_money(reversal.amount)}.',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Back'),
            ),
            FilledButton(
              key: ValueKey('$action-expense-reversal'),
              onPressed: () async {
                if (!(formKey.currentState?.validate() ?? false) ||
                    !affirmed ||
                    reversal.serverId == null) {
                  return;
                }
                final saved = await _runFinanceMutation(
                  request: () => _financeApi.post(
                    '/api/schools/${widget.customSchoolId}/finance/reversals/${reversal.serverId}/$action',
                    body: {'note': note.text.trim()},
                  ),
                  successMessage: switch (action) {
                    'approve' => 'Expense reversal approved.',
                    'decline' => 'Expense reversal declined.',
                    _ => 'Expense reversal cancelled.',
                  },
                );
                if (saved && dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: action == 'approve' ? AppColors.red : _green,
              ),
              child: Text(action == 'approve' ? 'Approve reversal' : title),
            ),
          ],
        ),
      ),
    );
  }

  ApprovalItem _reversalReviewItem(
    _ExpenseReversal reversal,
    _ExpenseRecord expense,
  ) {
    final pocket = expense.channel == _PaymentChannel.floatMomo
        ? 'MoMo'
        : 'Cash';
    final funding = expense.source == _ExpenseSource.pettyCash
        ? 'Petty cash · $pocket pocket'
        : expense.source.label;
    final fields = {
      'Expense ID': expense.expenseId,
      'Description': expense.description,
      'Recorded amount': _money(expense.amount),
      'Amount to reverse': _money(reversal.amount),
      'Funding source': funding,
      'Payment channel': expense.recordedPaymentMethod ?? expense.channel.label,
      'Payee': expense.payee,
      'Receipt': expense.receiptNumber,
      'Reason type': reversal.reasonLabel,
    };
    return ApprovalItem(
      key: 'FINANCE_EXPENSE_REVERSAL:${reversal.serverId}',
      type: 'FINANCE_EXPENSE_REVERSAL',
      entityId: reversal.serverId!,
      category: 'Expenses & petty cash',
      title: 'Expense reversal · ${reversal.reference}',
      subtitle: expense.description,
      status: 'PENDING_APPROVAL',
      amount: reversal.amount,
      requesterName: reversal.requester,
      approverName: reversal.approver,
      reason: reversal.notes,
      requesterNote: reversal.notes,
      submittedAt: reversal.requestedAt,
      canApprove: true,
      canReject: true,
      canWithdraw: false,
      sourcePage: 'expenses',
      detailSections: [
        ApprovalDetailSection(
          title: 'Expense reversal request',
          description: '',
          entries: [
            ApprovalDetailEntry(
              title: expense.expenseId,
              subtitle: expense.description,
              fields: [
                for (final field in fields.entries)
                  ApprovalDetailField(
                    label: field.key,
                    value: field.value,
                    emphasized: false,
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _reviewExpenseReversal(_ExpenseReversal reversal) async {
    final reversalId = reversal.serverId;
    if (reversalId == null) {
      _snack('This reversal cannot be opened right now.');
      return;
    }
    if (!_isCurrentUser(reversal.approverUserId) ||
        _isCurrentUser(reversal.requesterUserId) ||
        reversal.status != _ExpenseReversalStatus.pending) {
      return;
    }
    try {
      final expense = _expenses
          .where((item) => item.serverId == reversal.parentTransactionId)
          .firstOrNull;
      ApprovalItem? approval;
      if (expense != null) {
        approval = _reversalReviewItem(reversal, expense);
      } else {
        // An older expense may be outside the loaded term.
        final inbox = await _approvalApi.getInbox(widget.customSchoolId);
        approval = inbox.myApprovals
            .where(
              (item) =>
                  item.type == 'FINANCE_EXPENSE_REVERSAL' &&
                  item.entityId == reversalId,
            )
            .firstOrNull;
      }
      if (!mounted) return;
      if (approval == null) {
        _snack('This reversal is no longer waiting for your review.');
        await _loadFinanceWorkspace(showLoading: false);
        return;
      }
      final selectedApproval = approval;
      await showApprovalItemPanel(
        context: context,
        item: selectedApproval,
        onAction: (action, reason) async {
          await _approvalApi.performAction(
            schoolId: widget.customSchoolId,
            item: selectedApproval,
            action: action,
            reason: reason,
          );
        },
        onReload: () {
          unawaited(_loadFinanceWorkspace(showLoading: false));
        },
      );
    } on ApprovalApiException catch (error) {
      if (mounted) _snack(error.message);
    }
  }

  bool _canRequestExpenseReversal(_ExpenseRecord item) {
    final hasPostedFinancialEffect =
        item.status == _ExpenseStatus.complete ||
        item.status == _ExpenseStatus.ratified ||
        item.status == _ExpenseStatus.pendingRatification ||
        item.status == _ExpenseStatus.pendingVarianceReview;
    return _canViewAllFinance &&
        item.serverId != null &&
        item.amount > 0 &&
        hasPostedFinancialEffect &&
        item.refundedAmount <= 0 &&
        item.reversal == null &&
        item.status != _ExpenseStatus.reversed &&
        item.status != _ExpenseStatus.pendingReversal;
  }

  Future<void> _openExpenseDetailDialog(_ExpenseRecord item) async {
    final linkedRequisition = _requisitions
        .where(
          (requisition) =>
              item.requisitionId != null &&
              (requisition.id == item.requisitionId ||
                  requisition.serverId?.toString() == item.requisitionId),
        )
        .firstOrNull;
    final requisitionReference = _requisitionReference(item.requisitionId);
    final requestedItems = linkedRequisition?.purchase.items ?? const [];
    final approvedAmount =
        item.approvedAmount ?? linkedRequisition?.approvedAmount;
    final approvalLabel = item.isEmergency
        ? 'Verbal estimate'
        : 'Approved amount';
    final difference = approvedAmount == null
        ? 0.0
        : item.amount - approvedAmount;
    final paymentMethod = item.recordedPaymentMethod ?? item.channel.label;
    final showNet =
        item.refundedAmount > 0 || item.status == _ExpenseStatus.reversed;
    Future<dynamic>? reviewHistory;

    Widget section(
      String title, {
      String? summary,
      required List<Widget> children,
      ValueChanged<bool>? onExpansionChanged,
    }) {
      const divider = Border(top: BorderSide(color: AppColors.border));
      return ExpansionTile(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: summary == null
            ? null
            : Text(summary, style: const TextStyle(color: AppColors.muted)),
        dense: true,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        shape: divider,
        collapsedShape: divider,
        onExpansionChanged: onExpansionChanged,
        children: children,
      );
    }

    await showDialog<void>(
      context: context,
      builder: (context) => FinanceFormDialog(
        title: item.description,
        subtitle: item.expenseId,
        primaryLabel: 'Close',
        showSecondaryAction: false,
        width: 560,
        onPrimary: () => Navigator.pop(context),
        persistentActions: [
          _expenseDetailActions(context, item, linkedRequisition),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Actual expense',
                      style: TextStyle(color: AppColors.muted),
                    ),
                    Text(
                      _money(item.amount),
                      style: const TextStyle(
                        color: AppColors.text,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                _StatusPill(label: item.status.label, color: item.status.color),
              ],
            ),
            if (showNet) ...[
              const SizedBox(height: 6),
              Text(
                [
                  if (item.refundedAmount > 0)
                    'Refunded ${_money(item.refundedAmount)}',
                  'Net ${_money(item.accountingAmount)}',
                ].join(' · '),
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
            const SizedBox(height: 16),
            section(
              'Payment record',
              summary: '${item.source.label} · $paymentMethod',
              children: [
                if (_hasUsableDate(item.transactionDate))
                  _InfoRow('Payment date', _date(item.transactionDate)),
                if (item.payee != 'Not provided') _InfoRow('Payee', item.payee),
                _InfoRow('Recorded by', item.recordedBy),
                _InfoRow('Receipt', item.receiptSummary),
                if (item.momoFee > 0) ...[
                  _InfoRow('MoMo fee', _money(item.momoFee)),
                  _InfoRow('Total paid', _money(item.amount + item.momoFee)),
                ],
                if (item.linkedExpenseId != null)
                  _InfoRow('Linked expense', item.linkedExpenseId!),
              ],
            ),
            if (requestedItems.isNotEmpty || item.purchase.hasDetails)
              section(
                'Purchase details',
                children: [
                  const SizedBox(height: 8),
                  if (requestedItems.isNotEmpty)
                    _PurchaseItemList(
                      title: 'Requested items',
                      items: requestedItems,
                      showTotal: true,
                    ),
                  if (item.purchase.items.isNotEmpty) ...[
                    if (requestedItems.isNotEmpty)
                      const Divider(height: 28, color: AppColors.border),
                    _PurchaseItemList(
                      title: 'Actual items',
                      items: item.purchase.items,
                      showTotal: true,
                    ),
                  ],
                  if (item.purchase.receipts.isNotEmpty) ...[
                    const Divider(height: 28, color: AppColors.border),
                    const _PurchaseHeading('Supplier receipts'),
                    for (final receipt in item.purchase.receipts)
                      _InfoRow(
                        receipt.receiptLabel,
                        _money(receipt.cents / 100),
                      ),
                  ],
                  if (item.purchase.reason.isNotEmpty) ...[
                    const Divider(height: 28, color: AppColors.border),
                    const _PurchaseLabel('Reason for changes'),
                    Text(item.purchase.reason),
                  ],
                ],
              ),
            if (approvedAmount != null ||
                requisitionReference != null ||
                item.isEmergency)
              section(
                'Approval',
                summary: approvedAmount == null
                    ? requisitionReference
                    : '$approvalLabel ${_money(approvedAmount)}',
                children: [
                  if (requisitionReference != null)
                    _InfoRow('Requisition', requisitionReference),
                  if (linkedRequisition?.approver case final approver?)
                    _InfoRow('Approver', approver),
                  if (linkedRequisition?.approvedAt case final approvedAt?)
                    _InfoRow('Approved on', _date(approvedAt)),
                  if (item.isEmergency)
                    _InfoRow('Emergency approval', item.approvalStatus.label),
                  if (approvedAmount != null)
                    _InfoRow(
                      'Difference',
                      difference.abs() <= 0.005
                          ? 'No variance'
                          : '${_money(difference.abs())} ${difference > 0 ? 'higher' : 'lower'} than approved',
                    ),
                  if (item.varianceStatus != _VarianceStatus.none)
                    _InfoRow('Review status', item.varianceStatus.label),
                ],
              ),
            section(
              'Transaction history',
              children: [
                _ExpenseTransactionHistory(
                  item: item,
                  requisition: requisitionReference,
                ),
              ],
            ),
            if (item.serverId != null ||
                item.notes.isNotEmpty ||
                item.varianceExplanation.isNotEmpty ||
                item.varianceReviewNotes.isNotEmpty)
              StatefulBuilder(
                builder: (context, setSectionState) => section(
                  'Notes and review',
                  onExpansionChanged: (expanded) {
                    if (!expanded ||
                        reviewHistory != null ||
                        item.serverId == null) {
                      return;
                    }
                    setSectionState(() {
                      reviewHistory = _financeApi.get(
                        '/api/schools/${widget.customSchoolId}/finance/notes',
                        query: {
                          'parentType': 'TRANSACTION',
                          'parentId': '${item.serverId}',
                        },
                      );
                    });
                  },
                  children: [
                    if (item.notes.isNotEmpty)
                      _InfoRow('Expense note', item.notes),
                    if (item.varianceExplanation.isNotEmpty)
                      _InfoRow(
                        'Variance explanation',
                        item.varianceExplanation,
                      ),
                    if (item.varianceReviewNotes.isNotEmpty)
                      _InfoRow('Review note', item.varianceReviewNotes),
                    if (reviewHistory != null)
                      FutureBuilder<dynamic>(
                        future: reviewHistory,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const LinearProgressIndicator();
                          }
                          if (snapshot.hasError) {
                            return const Text(
                              'Review history could not be loaded.',
                            );
                          }
                          final entries = _financeHistoryEntries(snapshot.data);
                          if (entries.isEmpty) {
                            return const Text('No review entries.');
                          }
                          return Column(
                            children: [
                              for (final entry in entries)
                                _ActionTile(
                                  icon: entry.icon,
                                  iconColor: entry.color,
                                  title: entry.label,
                                  subtitle:
                                      '${entry.author} · ${_dateTime(entry.createdAt)}\n${entry.note}',
                                ),
                            ],
                          );
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _expenseDetailActions(
    BuildContext dialogContext,
    _ExpenseRecord item,
    _RequisitionRecord? linkedRequisition,
  ) {
    PopupMenuItem<VoidCallback> action(
      String label,
      VoidCallback callback, {
      bool closeDetails = true,
    }) => PopupMenuItem(
      value: () {
        if (closeDetails) Navigator.pop(dialogContext);
        callback();
      },
      child: Text(label),
    );

    return PopupMenuButton<VoidCallback>(
      tooltip: 'Expense detail actions',
      onSelected: (callback) => callback(),
      itemBuilder: (context) => [
        if (linkedRequisition != null)
          action(
            'Open requisition',
            () => _openRequisitionWorkspace(linkedRequisition),
          ),
        action('Print', () => _printExpenseRecord(item), closeDetails: false),
        action(
          'Download',
          () => _downloadExpenseCopy(item),
          closeDetails: false,
        ),
        if (item.amount > 0 && item.refundableAmount > 0)
          action('Record refund', () => _openRefundDialog(item)),
        if (_canRequestExpenseReversal(item))
          action('Request reversal', () => _openExpenseReversalDialog(item)),
        if (item.reversal case final reversal?
            when reversal.status == _ExpenseReversalStatus.pending &&
                _isCurrentUser(reversal.requesterUserId))
          action(
            'Cancel reversal',
            () => _decideExpenseReversal(reversal, 'cancel'),
          ),
        if (item.reversal case final reversal?
            when reversal.status == _ExpenseReversalStatus.pending &&
                _isCurrentUser(reversal.approverUserId)) ...[
          action(
            'Decline reversal',
            () => _decideExpenseReversal(reversal, 'decline'),
          ),
          action(
            'Approve reversal',
            () => _decideExpenseReversal(reversal, 'approve'),
          ),
        ],
        if (_canApproveFinance &&
            item.approvalStatus == _ExpenseApprovalStatus.pendingRatification)
          action('Ratify emergency', () => _ratifyExpense(item)),
        if (_canApproveFinance &&
            item.varianceStatus == _VarianceStatus.pendingReview)
          action('Review variance', () => _openVarianceReviewDialog(item)),
      ],
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Actions'),
            SizedBox(width: 4),
            Icon(Icons.expand_more, size: 18),
          ],
        ),
      ),
    );
  }

  void _printExpenseRecord(_ExpenseRecord item) =>
      unawaited(_exportExpenseRecord(item, forPrinting: true));

  void _downloadExpenseCopy(_ExpenseRecord item) =>
      unawaited(_exportExpenseRecord(item, forPrinting: false));

  Future<void> _exportExpenseRecord(
    _ExpenseRecord item, {
    required bool forPrinting,
  }) async {
    final reference = item.expenseId;
    final fileName =
        '${reference.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '-')}.pdf';
    final requisition = _requisitionReference(item.requisitionId);
    try {
      final bytes = await buildExpenseRecordPdf(
        schoolId: widget.customSchoolId,
        reference: reference,
        description: item.description,
        sections: [
          (
            'Payment record',
            [
              ('Status', item.status.label),
              ('Actual expense', _money(item.amount)),
              if (item.momoFee > 0) ...[
                ('MoMo fee', _money(item.momoFee)),
                ('Total paid', _money(item.amount + item.momoFee)),
              ],
              if (item.refundedAmount > 0)
                ('Refunded', _money(item.refundedAmount)),
              if (item.refundedAmount > 0 ||
                  item.status == _ExpenseStatus.reversed)
                ('Net expense', _money(item.accountingAmount)),
              ('Funding source', item.source.label),
              (
                'Payment method',
                item.recordedPaymentMethod ?? item.channel.label,
              ),
              if (_hasUsableDate(item.transactionDate))
                ('Payment date', _date(item.transactionDate)),
              ('Payee', item.payee),
              ('Recorded by', item.recordedBy),
              if (item.receiptNumber.isNotEmpty)
                ('Receipt', item.receiptNumber),
              for (final line in item.purchase.items)
                (line.itemLabel, _money(line.cents / 100)),
              for (final receipt in item.purchase.receipts)
                (receipt.receiptLabel, _money(receipt.cents / 100)),
              if (item.purchase.reason.isNotEmpty)
                ('Reason for changes', item.purchase.reason),
              if (item.notes.isNotEmpty) ('Note', item.notes),
            ],
          ),
          if (requisition != null || item.approvedAmount != null)
            (
              'Approval',
              [
                if (requisition != null) ('Requisition', requisition),
                if (item.approvedAmount case final approved?)
                  (
                    item.isEmergency ? 'Verbal estimate' : 'Approved amount',
                    _money(approved),
                  ),
              ],
            ),
          for (final refund in item.refunds)
            (
              'Refund received · ${refund.refundId}',
              [
                ('Amount', _money(refund.amount)),
                ('Date received', _date(refund.receivedDate)),
                ('Received into', refund.destination),
                ('Payment method', refund.paymentMethod),
                ('Recorded by', refund.recordedBy),
                if (refund.reference.isNotEmpty) ('Receipt', refund.reference),
                if (refund.reason.isNotEmpty) ('Reason', refund.reason),
              ],
            ),
          for (final reversal in item.reversals)
            (
              'Reversal · ${reversal.reference}',
              [
                ('Status', reversal.status.label),
                ('Amount', _money(reversal.amount)),
                ('Requested on', _date(reversal.requestedAt)),
                ('Recorded by', reversal.recordedBy),
                if (reversal.decidedBy case final approver?)
                  ('Decided by', approver),
                if (reversal.decidedAt case final date?)
                  ('Decided on', _date(date)),
                ('Reason', reversal.reasonLabel),
                if (reversal.notes.isNotEmpty) ('Note', reversal.notes),
              ],
            ),
        ],
      );
      if (!mounted) return;
      if (forPrinting) {
        await Printing.layoutPdf(name: fileName, onLayout: (_) => bytes);
      } else {
        await _saveFinancePdf(fileName, bytes);
      }
    } catch (_) {
      if (mounted) {
        _snack(
          forPrinting
              ? 'The expense could not be opened for printing.'
              : 'The expense copy could not be downloaded.',
        );
      }
    }
  }

  void _openReconciliationRequestDialog() {
    final staff = _reconciliationAssignees;
    if (staff.isEmpty) {
      unawaited(
        _showBlockingNotice(
          title: 'No eligible staff available',
          message:
              'Choose another eligible finance staff member to count the balances.',
          icon: Icons.person_search_outlined,
        ),
      );
      return;
    }
    final assigneeSearch = TextEditingController();
    final reason = TextEditingController(text: 'Weekly petty cash close');
    final formKey = GlobalKey<FormState>();
    _FinanceActor? selectedAssignee;
    String actorLabel(_FinanceActor actor) => [
      actor.name,
      if (actor.role.isNotEmpty) displayRoleName(actor.role),
      if (actor.username.isNotEmpty) actor.username,
    ].join(' · ');
    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => FinanceFormDialog(
          title: 'Request reconciliation',
          subtitle:
              'Choose a custodian to count cash and MoMo. You will confirm the count together.',
          primaryLabel: 'Send request',
          width: 560,
          onPrimary: () async {
            if (!(formKey.currentState?.validate() ?? false)) return;
            final assignee = selectedAssignee!;
            final requestReason = reason.text.trim();
            final saved = await _runFinanceMutation(
              request: () => _financeApi.post(
                '/api/schools/${widget.customSchoolId}/finance/reconciliations',
                body: {
                  'academicTermId': _academicTermId,
                  'assignedToUserId': assignee.id,
                  'assignedTo': assignee.name,
                  'reason': requestReason,
                },
              ),
              successMessage:
                  'Reconciliation request sent to ${assignee.name}.',
            );
            if (saved && context.mounted) Navigator.pop(context);
          },
          child: Form(
            key: formKey,
            child: Column(
              children: [
                _FormSection(
                  title: 'Assignment',
                  child: Column(
                    children: [
                      FormField<int>(
                        key: const ValueKey('reconciliation-assignee-field'),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (_) {
                          final assignee = selectedAssignee;
                          if (assignee == null) {
                            return 'Choose the staff member responsible for the count.';
                          }
                          if (assigneeSearch.text.trim() !=
                              actorLabel(assignee)) {
                            return 'Select a staff member from the search results.';
                          }
                          return null;
                        },
                        builder: (field) => DropdownMenu<int>(
                          key: const ValueKey('reconciliation-assignee-search'),
                          controller: assigneeSearch,
                          expandedInsets: EdgeInsets.zero,
                          menuHeight: 300,
                          enableFilter: true,
                          enableSearch: true,
                          requestFocusOnTap: true,
                          label: const Text(
                            'Staff responsible for confirmation',
                          ),
                          hintText: 'Search by name, username, or role',
                          leadingIcon: const Icon(Icons.person_search_outlined),
                          errorText: field.errorText,
                          filterCallback: (entries, filter) {
                            final query = filter.trim().toLowerCase();
                            if (query.isEmpty) return entries;
                            return entries
                                .where(
                                  (entry) =>
                                      entry.label.toLowerCase().contains(query),
                                )
                                .take(20)
                                .toList();
                          },
                          dropdownMenuEntries: staff
                              .map(
                                (actor) => DropdownMenuEntry<int>(
                                  value: actor.id,
                                  label: actorLabel(actor),
                                  leadingIcon: const Icon(
                                    Icons.account_circle_outlined,
                                  ),
                                ),
                              )
                              .toList(),
                          onSelected: (value) {
                            final matches = staff.where(
                              (actor) => actor.id == value,
                            );
                            final assignee = matches.isEmpty
                                ? null
                                : matches.first;
                            setDialogState(() => selectedAssignee = assignee);
                            field.didChange(value);
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: reason,
                        maxLines: 2,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter the reason for this reconciliation.'
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Reason or cycle note',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const _InlineNotice(
                  icon: Icons.lock_outline,
                  color: AppColors.amber,
                  text:
                      'This only creates a task. The system balance is captured when the responsible staff member starts the count, not when this request is sent.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _reviewReconciliation(_ReconciliationRecord item) async {
    if (!_isAssignedReview(item) ||
        item.serverId == null ||
        item.actualCash == null ||
        item.actualMomo == null ||
        !item.hasSnapshot) {
      return;
    }
    final matches =
        item.actualCash == item.expectedCash &&
        item.actualMomo == item.expectedMomo;
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => FinanceFormDialog(
          title: 'Confirm count with ${item.assignedTo}',
          subtitle: item.reference,
          primaryLabel: 'Confirm together',
          onPrimary: saving
              ? null
              : () async {
                  setDialogState(() => saving = true);
                  final saved = await _runFinanceMutation(
                    request: () => _financeApi.post(
                      '/api/schools/${widget.customSchoolId}/finance/reconciliations/${item.serverId}/review',
                      body: {
                        'actualCash': item.actualCash,
                        'actualMomo': item.actualMomo,
                      },
                    ),
                    successMessage: matches
                        ? 'Both confirmations recorded. Reconciliation complete.'
                        : 'Both confirmations recorded. The variance needs resolution.',
                  );
                  if (!context.mounted) return;
                  if (saved) {
                    Navigator.pop(context);
                  } else {
                    setDialogState(() => saving = false);
                  }
                },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _InfoRow('Cash counted', _money(item.actualCash!)),
              _InfoRow('MoMo counted', _money(item.actualMomo!)),
              const Divider(),
              Text(
                'I confirm that I verified these amounts with ${item.assignedTo}.',
              ),
              const SizedBox(height: 8),
              Text(
                matches
                    ? 'Both balances match. Confirming completes this reconciliation.'
                    : 'The variance will remain open for resolution.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _startReconciliation(_ReconciliationRecord item) async {
    if (_startingReconciliation || !_isCurrentUser(item.assignedToUserId)) {
      return;
    }
    if (item.serverId == null) {
      _snack(
        'This reconciliation is missing its server ID. Refresh and retry.',
      );
      return;
    }
    setState(() => _startingReconciliation = true);
    final saved = await _runFinanceMutation(
      request: () => _financeApi.post(
        '/api/schools/${widget.customSchoolId}/finance/reconciliations/${item.serverId}/start',
      ),
      successMessage:
          'Count started. The current Cash and MoMo balances have been captured for ${item.reference}.',
    );
    if (!mounted) return;
    setState(() => _startingReconciliation = false);
    // The workspace refresh replaces the selected record with the saved snapshot.
    final started = _selectedReconciliation;
    if (saved &&
        _financeLedgerPage == _FinanceLedgerPage.reconciliationDetail &&
        started != null &&
        started.serverId == item.serverId &&
        _isCurrentUser(started.assignedToUserId) &&
        started.status == _ReconciliationStatus.inProgress &&
        started.hasSnapshot) {
      _openReconciliationConfirmationDialog(started);
    }
  }

  void _openReconciliationConfirmationDialog(_ReconciliationRecord item) {
    if (!_isCurrentUser(item.assignedToUserId)) return;
    if (!item.hasSnapshot) {
      _snack('Start the reconciliation before recording the physical count.');
      return;
    }
    var cashInput = '';
    var momoInput = '';
    var notes = item.notes;
    var evidence = item.evidenceReference;
    var saving = false;
    final formKey = GlobalKey<FormState>();

    Widget countField(String label, ValueChanged<String> onChanged) =>
        TextFormField(
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autovalidateMode: AutovalidateMode.onUserInteraction,
          onChanged: onChanged,
          validator: (value) => _exactMoneyInput(value ?? '') == null
              ? 'Enter the counted amount or 0.'
              : null,
          decoration: InputDecoration(
            labelText: label,
            prefixText: 'GH¢ ',
            errorMaxLines: 2,
          ),
        );

    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final actualCash = _exactMoneyInput(cashInput);
          final actualMomo = _exactMoneyInput(momoInput);
          final entered = actualCash != null && actualMomo != null;
          final cashDifference = entered
              ? ((actualCash - item.expectedCash!) * 100).round()
              : 0;
          final momoDifference = entered
              ? ((actualMomo - item.expectedMomo!) * 100).round()
              : 0;
          final matches = cashDifference == 0 && momoDifference == 0;
          final variance = (cashDifference + momoDifference) / 100;
          final offsetting = !matches && variance == 0;
          return FinanceFormDialog(
            title: 'Confirm reconciliation',
            subtitle:
                '${item.reference} · ${item.requestedBy} will confirm your count.',
            primaryLabel: 'Record confirmation',
            width: 560,
            onPrimary: saving
                ? null
                : () async {
                    if (saving ||
                        !(formKey.currentState?.validate() ?? false)) {
                      return;
                    }
                    if (!entered || item.serverId == null) return;
                    setDialogState(() => saving = true);
                    final saved = await _runFinanceMutation(
                      request: () => _financeApi.post(
                        '/api/schools/${widget.customSchoolId}/finance/reconciliations/${item.serverId}/confirm',
                        body: {
                          'actualCash': actualCash,
                          'actualMomo': actualMomo,
                          'evidenceReference': evidence.trim(),
                          'note': notes.trim(),
                        },
                      ),
                      successMessage:
                          'Count submitted for administrator confirmation.',
                    );
                    if (saved && context.mounted) {
                      Navigator.pop(context);
                    } else if (context.mounted) {
                      setDialogState(() => saving = false);
                    }
                  },
            child: Form(
              key: formKey,
              child: Column(
                children: [
                  _DialogSummary(
                    title: 'System expected total',
                    value: _money(item.expectedTotal),
                    subtitle:
                        'Cash ${_money(item.expectedCash!)} · MoMo ${_money(item.expectedMomo!)}',
                    color: AppColors.blue,
                  ),
                  const SizedBox(height: 14),
                  _FormSection(
                    title: 'Counted balances',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Enter both balances. Type 0 for an empty pocket.',
                        ),
                        const SizedBox(height: 12),
                        countField(
                          'Physical cash counted',
                          (value) => setDialogState(() => cashInput = value),
                        ),
                        const SizedBox(height: 12),
                        countField(
                          'MoMo wallet balance',
                          (value) => setDialogState(() => momoInput = value),
                        ),
                      ],
                    ),
                  ),
                  if (entered) ...[
                    const SizedBox(height: 14),
                    _DialogSummary(
                      title: matches ? 'Balances match' : 'Variance to review',
                      value: offsetting
                          ? 'Cash and MoMo differ'
                          : _money(variance.abs()),
                      subtitle: matches
                          ? 'The requesting administrator must also confirm the count.'
                          : offsetting
                          ? 'The total matches, but each pocket has a difference of ${_money(cashDifference.abs() / 100)}.'
                          : '${variance > 0 ? 'Surplus' : 'Shortfall'} recorded for review. Record any correction separately.',
                      color: matches ? AppColors.green : AppColors.red,
                    ),
                  ],
                  const SizedBox(height: 14),
                  _FormSection(
                    title: 'Evidence and notes',
                    child: Column(
                      children: [
                        TextFormField(
                          initialValue: item.evidenceReference,
                          onChanged: (value) => evidence = value,
                          decoration: const InputDecoration(
                            labelText:
                                'Cash count sheet or statement reference (optional)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          initialValue: item.notes,
                          onChanged: (value) => notes = value,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Notes (optional)',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickReconciliationDate({required bool from}) async {
    final current = from ? _reconciliationFromDate : _reconciliationToDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (from) {
        _reconciliationFromDate = picked;
        if (_reconciliationToDate != null &&
            _reconciliationToDate!.isBefore(picked)) {
          _reconciliationToDate = picked;
        }
      } else {
        _reconciliationToDate = picked;
        if (_reconciliationFromDate != null &&
            picked.isBefore(_reconciliationFromDate!)) {
          _reconciliationFromDate = picked;
        }
      }
    });
  }

  void _openVarianceClosureDialog(_ReconciliationRecord item) {
    final resolution = TextEditingController(text: item.varianceResolution);
    var followUpType = item.totalVariance < 0
        ? _FollowUpType.staffRecovery
        : _FollowUpType.cashSurplus;
    final formKey = GlobalKey<FormState>();
    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => FinanceFormDialog(
          title: 'Close reconciliation variance',
          subtitle:
              '${item.reference} has a ${item.totalVariance > 0 ? 'surplus' : 'shortfall'} of ${_money(item.totalVariance.abs())}.',
          primaryLabel: followUpType == _FollowUpType.otherFinancialIssue
              ? 'Create follow-up'
              : 'Close variance',
          width: 560,
          onPrimary: () async {
            if (!(formKey.currentState?.validate() ?? false)) return;
            final note = resolution.text.trim();
            if (item.serverId == null) {
              return;
            }
            if (followUpType == _FollowUpType.otherFinancialIssue) {
              final termId = _academicTermId;
              if (termId == null) return;
              final saved = await _runFinanceMutation(
                request: () => _financeApi.post(
                  '/api/schools/${widget.customSchoolId}/finance/follow-ups',
                  body: {
                    'academicTermId': termId,
                    'type': 'OTHER',
                    'relatedReference': item.reference,
                    'responsibleParty': item.assignedTo,
                    'amount': item.totalVariance.abs(),
                    'description': note,
                    'dueDate': DateTime.now()
                        .add(const Duration(days: 7))
                        .toIso8601String()
                        .split('T')
                        .first,
                    'note':
                        'Other financial issue recorded from an unresolved reconciliation variance.',
                  },
                ),
                successMessage:
                    'Follow-up created. The reconciliation remains open and no balance was adjusted.',
              );
              if (saved && context.mounted) Navigator.pop(context);
              return;
            }
            final resolutionType = switch (followUpType) {
              _FollowUpType.staffRecovery => 'RECOVER_FROM_STAFF',
              _FollowUpType.cashSurplus => 'EXCESS_RETURN',
              _FollowUpType.unconfirmedTransfer => 'CORRECT_ENTRY',
              _ => 'WRITE_OFF',
            };
            final resolved = await _runFinanceMutation(
              request: () async {
                await _financeApi.post(
                  '/api/schools/${widget.customSchoolId}/finance/reconciliations/${item.serverId}/resolve',
                  body: {
                    'resolutionType': resolutionType,
                    'responsibleParty': item.assignedTo,
                    'notes': note,
                  },
                );
                return _financeApi.post(
                  '/api/schools/${widget.customSchoolId}/finance/reconciliations/${item.serverId}/close',
                  body: const {},
                );
              },
              successMessage:
                  'Variance closed and the linked financial follow-up was recorded.',
            );
            if (resolved && context.mounted) Navigator.pop(context);
          },
          child: Form(
            key: formKey,
            child: Column(
              children: [
                _DialogSummary(
                  title: 'Recorded variance',
                  value: _money(item.totalVariance.abs()),
                  subtitle:
                      '${item.totalVariance > 0 ? 'Surplus' : 'Shortfall'} · expected ${_money(item.expectedTotal)} · counted ${_money(item.actualTotal)}',
                  color: AppColors.red,
                ),
                const SizedBox(height: 14),
                const _InlineNotice(
                  icon: Icons.account_tree_outlined,
                  color: AppColors.amber,
                  text:
                      'Closing documents the reconciliation decision and creates a separate financial follow-up. The follow-up keeps the recovery, evidence, or write-off trail visible without treating it as an ordinary expense.',
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<_FollowUpType>(
                  value: followUpType,
                  decoration: const InputDecoration(
                    labelText: 'Follow-up route',
                  ),
                  items:
                      const [
                            _FollowUpType.staffRecovery,
                            _FollowUpType.cashShortage,
                            _FollowUpType.cashSurplus,
                            _FollowUpType.unconfirmedTransfer,
                            _FollowUpType.otherFinancialIssue,
                          ]
                          .map(
                            (type) => DropdownMenuItem(
                              value: type,
                              child: Text(type.label),
                            ),
                          )
                          .toList(),
                  onChanged: (value) => setDialogState(
                    () => followUpType = value ?? followUpType,
                  ),
                ),
                const SizedBox(height: 14),
                if (followUpType == _FollowUpType.otherFinancialIssue) ...[
                  const _InlineNotice(
                    icon: Icons.info_outline,
                    color: AppColors.blue,
                    text:
                        'This creates a linked follow-up and leaves the variance open. No balance adjustment will be made.',
                  ),
                  const SizedBox(height: 14),
                ],
                TextFormField(
                  controller: resolution,
                  maxLines: 4,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? followUpType == _FollowUpType.otherFinancialIssue
                            ? 'Describe the financial issue.'
                            : 'Add a resolution note before closing the variance.'
                      : null,
                  decoration: InputDecoration(
                    labelText: followUpType == _FollowUpType.otherFinancialIssue
                        ? 'Issue description'
                        : 'Resolution note',
                    hintText: followUpType == _FollowUpType.otherFinancialIssue
                        ? 'Describe the issue that requires investigation.'
                        : 'Explain the investigation, decision, and any separate correction to be made.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openFollowUpDetailDialog(_FinancialFollowUp item) async {
    final linkedExpense = _expenses
        .where(
          (expense) =>
              (item.relatedTransactionId != null &&
                  expense.serverId == item.relatedTransactionId) ||
              expense.expenseId == item.relatedReference ||
              expense.serverId?.toString() == item.relatedReference,
        )
        .firstOrNull;
    final resolution = item.resolution;
    final canClose = !item.isClosed && _canApproveFinance;
    final noteFormKey = GlobalKey<FormState>();
    Future<List<_FollowUpNote>>? history;
    var note = '';
    var saving = false;

    Future<List<_FollowUpNote>> loadHistory() async {
      final response = await _financeApi.get(
        '/api/schools/${widget.customSchoolId}/finance/notes',
        query: {'parentType': 'FOLLOW_UP', 'parentId': '${item.serverId}'},
      );
      final entries = _financeNotes(response);
      if (resolution != null &&
          entries.isNotEmpty &&
          entries.last.text == resolution.text) {
        entries.removeLast();
      }
      return entries;
    }

    final selectedExpense = await showDialog<_ExpenseRecord>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => FinanceFormDialog(
          title: item.type.label,
          subtitle: '${item.reference} · ${item.status.label}',
          actionsAtTop: true,
          primaryLabel: canClose ? 'Close follow-up' : 'Done',
          showSecondaryAction: canClose,
          secondaryLabel: 'Cancel',
          onPrimary: saving
              ? null
              : () {
                  if (canClose) {
                    _openFollowUpClosureDialog(item, parentContext: context);
                  } else {
                    Navigator.pop(context);
                  }
                },
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _money(item.amount),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                [
                  item.owner,
                  if (!item.isClosed && item.dueDate != null)
                    'Due ${_date(item.dueDate!)}',
                ].join(' · '),
                style: const TextStyle(color: _muted),
              ),
              if (item.summary.isNotEmpty && resolution == null) ...[
                const SizedBox(height: 12),
                Text(item.summary),
              ],
              if (resolution != null) ...[
                const SizedBox(height: 14),
                const Text(
                  'Resolution',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(resolution.text),
              ],
              const SizedBox(height: 14),
              ExpansionTile(
                title: const Text('More details'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                shape: const Border(top: BorderSide(color: _border)),
                collapsedShape: const Border(top: BorderSide(color: _border)),
                onExpansionChanged: (expanded) {
                  if (expanded && history == null && item.serverId != null) {
                    setDialogState(() {
                      history = loadHistory();
                    });
                  }
                },
                children: [
                  if (resolution != null && item.summary.isNotEmpty)
                    _InfoRow('Description', item.summary),
                  _InfoRow('Funding source', item.fundingLabel),
                  if (_hasUsableDate(item.createdAt))
                    _InfoRow('Opened', _date(item.createdAt)),
                  if (item.isClosed && item.dueDate != null)
                    _InfoRow('Due date', _date(item.dueDate!)),
                  if (resolution != null)
                    _InfoRow(
                      'Closed by',
                      '${resolution.author} · ${_date(resolution.createdAt)}',
                    ),
                  if (linkedExpense != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => Navigator.pop(context, linkedExpense),
                        child: Text(
                          'Related expense · ${linkedExpense.expenseId}',
                        ),
                      ),
                    )
                  else if (item.relatedReference != 'Not linked')
                    _InfoRow('Related record', item.relatedReference),
                  if (history != null)
                    FutureBuilder<List<_FollowUpNote>>(
                      future: history,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError) {
                          return TextButton(
                            onPressed: () => setDialogState(() {
                              history = loadHistory();
                            }),
                            child: const Text('Retry loading activity'),
                          );
                        }
                        final entries = snapshot.data ?? const [];
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final entry in entries) ...[
                              const Divider(),
                              Text(
                                '${entry.author} · ${_date(entry.createdAt)}',
                                style: const TextStyle(color: _muted),
                              ),
                              Text(entry.text),
                            ],
                          ],
                        );
                      },
                    ),
                  if (!item.isClosed) ...[
                    const SizedBox(height: 12),
                    Form(
                      key: noteFormKey,
                      child: TextFormField(
                        maxLines: 3,
                        readOnly: saving,
                        onChanged: (value) => note = value,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Add a note before saving.'
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Note or evidence reference',
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: saving
                            ? null
                            : () async {
                                if (saving ||
                                    !(noteFormKey.currentState?.validate() ??
                                        false)) {
                                  return;
                                }
                                if (item.serverId == null) return;
                                setDialogState(() => saving = true);
                                final saved = await _runFinanceMutation(
                                  request: () => _financeApi.post(
                                    '/api/schools/${widget.customSchoolId}/finance/follow-ups/${item.serverId}/notes',
                                    body: {'note': note.trim()},
                                  ),
                                  successMessage: 'Follow-up note added.',
                                );
                                if (!context.mounted) return;
                                setDialogState(() {
                                  saving = false;
                                  if (saved) {
                                    noteFormKey.currentState?.reset();
                                    note = '';
                                    history = loadHistory();
                                  }
                                });
                              },
                        child: const Text('Save update'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && selectedExpense != null) {
      _openExpenseDetailDialog(selectedExpense);
    }
  }

  void _openFollowUpClosureDialog(
    _FinancialFollowUp item, {
    required BuildContext parentContext,
  }) {
    final resolution = TextEditingController();
    final cashReturned = TextEditingController();
    final momoReturned = TextEditingController();
    final reference = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final isFloatOverage = item.type == _FollowUpType.floatOverage;
    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final cash = _strictAmount(cashReturned.text) ?? 0;
          final momo = _strictAmount(momoReturned.text) ?? 0;
          final total = cash + momo;
          final difference = item.amount - total;
          return FinanceFormDialog(
            title: 'Close ${item.reference}',
            subtitle: isFloatOverage
                ? 'Record the excess moved back to school funds.'
                : 'Administrator resolution is required to close this record.',
            primaryLabel: isFloatOverage
                ? 'Record return & close'
                : 'Close follow-up',
            onPrimary: () async {
              final text = resolution.text.trim();
              if (!(formKey.currentState?.validate() ?? false)) return;
              if (item.serverId == null) return;
              final body = <String, dynamic>{'note': text};
              if (isFloatOverage) {
                body.addAll({
                  'cashAmount': cash,
                  'momoAmount': momo,
                  'reference': reference.text.trim(),
                });
              }
              final closed = await _runFinanceMutation(
                request: () => _financeApi.post(
                  '/api/schools/${widget.customSchoolId}/finance/follow-ups/${item.serverId}/close',
                  body: body,
                ),
                successMessage: isFloatOverage
                    ? '${item.reference} closed. ${_money(total)} was returned to school funds.'
                    : '${item.reference} closed with an administrator resolution.',
              );
              if (closed && context.mounted) {
                Navigator.pop(context);
                if (parentContext.mounted) Navigator.pop(parentContext);
              }
            },
            child: Form(
              key: formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                children: [
                  _InlineNotice(
                    icon: isFloatOverage
                        ? Icons.account_balance_outlined
                        : Icons.admin_panel_settings_outlined,
                    color: AppColors.amber,
                    text: isFloatOverage
                        ? 'Return exactly ${_money(item.amount)} from the Cash and/or MoMo pockets. The system will reduce the float and keep an auditable return record.'
                        : 'Closing preserves the case and its evidence trail. It does not remove the underlying expense, transfer, or reconciliation record.',
                  ),
                  if (isFloatOverage) ...[
                    const SizedBox(height: 14),
                    _FormSection(
                      title: 'Return to school funds',
                      child: Column(
                        children: [
                          _TwoFields(
                            left: TextFormField(
                              key: const ValueKey('overage-cash-returned'),
                              controller: cashReturned,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) => setDialogState(() {}),
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              validator: (value) {
                                final raw = value?.trim() ?? '';
                                final amount = raw.isEmpty
                                    ? 0
                                    : _strictAmount(raw);
                                if (amount == null) {
                                  return 'Enter a valid Cash amount.';
                                }
                                if (amount > _cashAvailable) {
                                  return 'Only ${_money(_cashAvailable)} is available.';
                                }
                                return null;
                              },
                              decoration: InputDecoration(
                                labelText: 'Cash returned',
                                hintText: '0.00',
                                helperText:
                                    '${_money(_cashAvailable)} available',
                              ),
                            ),
                            right: TextFormField(
                              key: const ValueKey('overage-momo-returned'),
                              controller: momoReturned,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) => setDialogState(() {}),
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              validator: (value) {
                                final raw = value?.trim() ?? '';
                                final amount = raw.isEmpty
                                    ? 0
                                    : _strictAmount(raw);
                                if (amount == null) {
                                  return 'Enter a valid MoMo amount.';
                                }
                                if (amount > _momoAvailable) {
                                  return 'Only ${_money(_momoAvailable)} is available.';
                                }
                                if ((cash + momo - item.amount).abs() > .005) {
                                  return 'Cash and MoMo must total ${_money(item.amount)}.';
                                }
                                return null;
                              },
                              decoration: InputDecoration(
                                labelText: 'MoMo returned',
                                hintText: '0.00',
                                helperText:
                                    '${_money(_momoAvailable)} available',
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const ValueKey('overage-return-reference'),
                            controller: reference,
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? 'Enter the bank deposit or transfer reference.'
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Transfer or deposit reference',
                              hintText:
                                  'Bank slip, transfer, or journal reference',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _DialogSummary(
                      title: difference.abs() <= .005
                          ? 'Amount ready to return'
                          : 'Amount still to allocate',
                      value: _money(
                        difference.abs() <= .005 ? total : difference,
                      ),
                      subtitle: difference.abs() <= .005
                          ? 'Cash ${_money(cash)} · MoMo ${_money(momo)} · destination School funds'
                          : 'Allocate exactly ${_money(item.amount)} before closing.',
                      color: difference.abs() <= .005
                          ? AppColors.green
                          : AppColors.amber,
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: resolution,
                    maxLines: 4,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Add a resolution note before closing this follow-up.'
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Resolution note',
                      hintText: isFloatOverage
                          ? 'State where the excess was returned and who verified it.'
                          : 'State the final decision, recovery, write-off, or correction.',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _ratifyExpense(_ExpenseRecord item) {
    if (!_canApproveFinance) {
      _snack('Your role cannot ratify expenses.');
      return;
    }
    if (item.serverId == null) {
      _snack(
        'This expense cannot be ratified because its server ID is missing.',
      );
      return;
    }
    _RequisitionRecord? linkedRequisition;
    if (item.requisitionId != null) {
      for (final requisition in _requisitions) {
        if (requisition.id == item.requisitionId ||
            requisition.serverId?.toString() == item.requisitionId) {
          linkedRequisition = requisition;
          break;
        }
      }
    }
    final requestedAmount =
        item.requestedAmount ??
        linkedRequisition?.requestedAmount ??
        item.approvedAmount;
    final verbalApprover = linkedRequisition?.verbalApprover;
    final note = TextEditingController();
    final formKey = GlobalKey<FormState>();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => FinanceFormDialog(
        title: 'Review emergency expense',
        subtitle: '${item.expenseId} · approval after payment',
        primaryLabel: 'Affirm and ratify',
        onPrimary: () async {
          if (!(formKey.currentState?.validate() ?? false)) return;
          final value = note.text.trim();
          Navigator.pop(dialogContext);
          await _runFinanceMutation(
            request: () => _financeApi.post(
              '/api/schools/${widget.customSchoolId}/finance/transactions/${item.serverId}/ratify',
              body: {'note': value},
            ),
            successMessage: '${item.expenseId} ratified.',
          );
        },
        child: Form(
          key: formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DialogSummary(
                title: 'Amount spent',
                value: _money(item.amount),
                subtitle:
                    '${item.channel.label} · ${_date(item.transactionDate)}',
                color: AppColors.amber,
              ),
              const SizedBox(height: 14),
              _FormSection(
                title: 'Approval check',
                child: Column(
                  children: [
                    _InfoRow('Purpose', item.description),
                    _InfoRow(
                      'Amount requested',
                      requestedAmount == null
                          ? 'Not recorded'
                          : _money(requestedAmount),
                    ),
                    _InfoRow('Amount spent', _money(item.amount)),
                    ...item.purchase.rows,
                    _InfoRow('Paid to', item.payee),
                    _InfoRow('Payment method', item.channel.label),
                    _InfoRow('Receipt reference', item.receiptSummary),
                    if (item.hasReceiptAttachment)
                      _InfoActionRow(
                        label: 'Receipt file',
                        actionLabel: 'View receipt',
                        icon: Icons.open_in_new_rounded,
                        onPressed: () => _openExpenseReceipt(item),
                      )
                    else
                      const _InfoRow('Receipt file', 'Not attached'),
                    _InfoRow(
                      'Prior authorisation',
                      verbalApprover == null || verbalApprover.trim().isEmpty
                          ? 'Verbal authorisation recorded'
                          : 'Given by $verbalApprover',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              FormField<bool>(
                key: const ValueKey('ratification-affirmation'),
                initialValue: false,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) => value == true
                    ? null
                    : 'Confirm the approval statement before ratifying.',
                builder: (field) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: field.value ?? false,
                      onChanged: field.didChange,
                      title: const Text(
                        'I affirm that I reviewed the request and amount spent, verified the recorded verbal authorisation, and approve this expense after the fact.',
                      ),
                    ),
                    if (field.hasError)
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Text(
                          field.errorText!,
                          style: TextStyle(
                            color: Theme.of(dialogContext).colorScheme.error,
                            fontSize: 12,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: note,
                minLines: 2,
                maxLines: 4,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Add a ratification note before continuing.'
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Approval note *',
                  hintText:
                      'Briefly state why the emergency expense is accepted.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openVarianceReviewDialog(_ExpenseRecord item) async {
    if (!_canApproveFinance) {
      _snack('Your role cannot review expense variances.');
      return;
    }
    if (item.serverId == null) {
      _snack(
        'This variance cannot be reviewed because its server ID is missing.',
      );
      return;
    }
    final reviewNotes = TextEditingController(text: item.varianceReviewNotes);
    var outcome = _VarianceOutcome.accept;
    final approved = item.approvedAmount ?? 0;
    final formKey = GlobalKey<FormState>();
    var history = <_FinanceHistoryEntry>[];
    try {
      final response = await _financeApi.get(
        '/api/schools/${widget.customSchoolId}/finance/notes',
        query: {'parentType': 'TRANSACTION', 'parentId': '${item.serverId}'},
      );
      history = _financeHistoryEntries(response);
    } on FinanceApiException {
      // A temporary history failure must not block the review action.
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => FinanceFormDialog(
          title: 'Review variance',
          subtitle:
              'Approved ${_money(approved)} · actual ${_money(item.amount)} · ${item.varianceLabel}',
          primaryLabel: 'Save review',
          width: 600,
          onPrimary: () async {
            if (!(formKey.currentState?.validate() ?? false)) return;
            final note = reviewNotes.text.trim();
            final apiOutcome = switch (outcome) {
              _VarianceOutcome.accept => 'ACCEPT',
              _VarianceOutcome.escalate => 'ESCALATE',
            };
            final saved = await _runFinanceMutation(
              request: () => _financeApi.post(
                '/api/schools/${widget.customSchoolId}/finance/transactions/${item.serverId}/resolve-variance',
                body: {'outcome': apiOutcome, 'note': note},
              ),
              successMessage: outcome == _VarianceOutcome.accept
                  ? '${item.expenseId} variance accepted.'
                  : '${item.expenseId} escalated to Financial Follow-ups.',
            );
            if (saved && context.mounted) Navigator.pop(context);
          },
          child: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FormSection(
                  title: 'Recorded difference',
                  child: Column(
                    children: [
                      _InfoRow('Approved', _money(approved)),
                      _InfoRow('Actual', _money(item.amount)),
                      ...item.purchase.rows,
                      _InfoRow('Difference', item.varianceLabel),
                      if (item.varianceExplanation.isNotEmpty)
                        _InfoRow(
                          'Recorded explanation',
                          item.varianceExplanation,
                        ),
                    ],
                  ),
                ),
                if (history.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _FormSection(
                    title: 'Previous review activity',
                    child: Column(
                      children: [
                        for (final entry in history)
                          _ActionTile(
                            icon: entry.icon,
                            iconColor: entry.color,
                            title: entry.label,
                            subtitle:
                                '${entry.author} · ${_dateTime(entry.createdAt)}\n${entry.note}',
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                const Text(
                  'Administrator outcome',
                  style: TextStyle(
                    color: AppColors.text,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                for (final value in _VarianceOutcome.values)
                  RadioListTile<_VarianceOutcome>(
                    value: value,
                    groupValue: outcome,
                    contentPadding: EdgeInsets.zero,
                    title: Text(value.label),
                    subtitle: Text(value.description),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => outcome = value);
                      }
                    },
                  ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: reviewNotes,
                  minLines: 3,
                  maxLines: 5,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Add a review note to keep the decision auditable.'
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Review note *',
                    hintText: 'State why this outcome is appropriate.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  double _parseAmount(String value) =>
      double.tryParse(value.replaceAll(',', '').replaceAll('GH¢', '').trim()) ??
      0;

  DateTime _startOfDay(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  DateTime _endOfDay(DateTime value) =>
      DateTime(value.year, value.month, value.day, 23, 59, 59, 999);

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showBlockingNotice({
    required String title,
    required String message,
    IconData icon = Icons.error_outline,
  }) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(icon, color: AppColors.amber, size: 34),
        title: Text(title),
        content: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.muted, height: 1.45),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton(
            style: _primaryButtonStyle(),
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Okay'),
          ),
        ],
      ),
    );
  }

  ButtonStyle _primaryButtonStyle() {
    return FilledButton.styleFrom(
      backgroundColor: _green,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }
}

class _ExpenseTable extends StatelessWidget {
  const _ExpenseTable({
    required this.expenses,
    required this.showSchoolTotals,
    required this.requisitionReference,
    required this.onRefund,
    required this.onReverse,
    required this.canReverse,
    required this.onView,
    required this.onPrint,
    required this.onDownload,
    this.allowFinancialActions = true,
    required this.sortField,
    required this.sortAscending,
    required this.onSort,
  });

  final List<_ExpenseRecord> expenses;
  final bool showSchoolTotals;
  final String? Function(String?) requisitionReference;
  final ValueChanged<_ExpenseRecord> onRefund;
  final ValueChanged<_ExpenseRecord> onReverse;
  final bool Function(_ExpenseRecord) canReverse;
  final ValueChanged<_ExpenseRecord> onView;
  final ValueChanged<_ExpenseRecord> onPrint;
  final ValueChanged<_ExpenseRecord> onDownload;
  final bool allowFinancialActions;
  final _ExpenseSortField sortField;
  final bool sortAscending;
  final ValueChanged<_ExpenseSortField> onSort;

  @override
  Widget build(BuildContext context) {
    if (expenses.isEmpty) {
      return const _EmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'No expenses found',
        subtitle: 'Try changing the filter or record a new expense.',
      );
    }
    if (showSchoolTotals) return _buildSchoolRegister();

    return _TableShell(
      columns: const [
        'Expense',
        'Funding / channel',
        'Requisition',
        'Amount',
        'Status',
        'Receipt',
        'Date',
        'Actions',
      ],
      customHeaders: {
        0: _ExpenseSortHeader(
          label: 'Expense',
          field: _ExpenseSortField.expense,
          activeField: sortField,
          ascending: sortAscending,
          onSort: onSort,
        ),
        3: _ExpenseSortHeader(
          label: 'Amount',
          field: _ExpenseSortField.amount,
          activeField: sortField,
          ascending: sortAscending,
          onSort: onSort,
        ),
        4: _ExpenseSortHeader(
          label: 'Status',
          field: _ExpenseSortField.status,
          activeField: sortField,
          ascending: sortAscending,
          onSort: onSort,
        ),
        6: _ExpenseSortHeader(
          label: 'Date',
          field: _ExpenseSortField.date,
          activeField: sortField,
          ascending: sortAscending,
          onSort: onSort,
        ),
      },
      rows: expenses
          .map(
            (item) => [
              _MainCell(
                title: item.description,
                subtitle: '${item.expenseId} · ${item.payee}',
                onTap: () => onView(item),
              ),
              _MainCell(title: item.source.label, subtitle: item.channel.label),
              Text(
                displayPublicIds(
                  requisitionReference(item.requisitionId) ?? 'Not linked',
                ),
              ),
              Text(
                _money(item.accountingAmount),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              _StatusPill(label: item.status.label, color: item.status.color),
              Text(item.receiptSummary),
              Text(_date(item.transactionDate)),
              _expenseActions(item),
            ],
          )
          .toList(),
    );
  }

  Widget _expenseActions(_ExpenseRecord item) =>
      PopupMenuButton<_ExpenseAction>(
        tooltip: 'Expense actions',
        onSelected: (action) {
          switch (action) {
            case _ExpenseAction.print:
              onPrint(item);
            case _ExpenseAction.download:
              onDownload(item);
            case _ExpenseAction.refund:
              onRefund(item);
            case _ExpenseAction.reverse:
              onReverse(item);
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: _ExpenseAction.print,
            child: ListTile(
              leading: Icon(Icons.print_outlined),
              title: Text('Print record'),
            ),
          ),
          const PopupMenuItem(
            value: _ExpenseAction.download,
            child: ListTile(
              leading: Icon(Icons.download_outlined),
              title: Text('Download copy'),
            ),
          ),
          if (allowFinancialActions &&
              item.amount > 0 &&
              item.refundableAmount > 0)
            const PopupMenuItem(
              value: _ExpenseAction.refund,
              child: ListTile(
                leading: Icon(Icons.undo_rounded),
                title: Text('Record refund'),
              ),
            ),
          if (allowFinancialActions && canReverse(item))
            const PopupMenuItem(
              value: _ExpenseAction.reverse,
              child: ListTile(
                leading: Icon(Icons.cancel_presentation_outlined),
                title: Text('Request reversal'),
              ),
            ),
        ],
        icon: const Icon(Icons.more_horiz),
      );

  Widget _buildSchoolRegister() => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 760;
      Widget header(String label, [_ExpenseSortField? field]) => field == null
          ? Text(
              label,
              style: const TextStyle(
                color: AppColors.muted,
                fontWeight: FontWeight.w700,
              ),
            )
          : _ExpenseSortHeader(
              label: label,
              field: field,
              activeField: sortField,
              ascending: sortAscending,
              onSort: onSort,
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: _schoolExpenseColumns(
                expense: header('Expense', _ExpenseSortField.expense),
                amounts: [
                  header('Paid'),
                  header('Refunded'),
                  header('Net', _ExpenseSortField.amount),
                ],
                status: header('Status', _ExpenseSortField.status),
                date: header('Date', _ExpenseSortField.date),
                actions: const SizedBox.shrink(),
              ),
            ),
          ] else
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                header('Expense', _ExpenseSortField.expense),
                header('Net', _ExpenseSortField.amount),
                header('Status', _ExpenseSortField.status),
                header('Date', _ExpenseSortField.date),
              ],
            ),
          for (final item in expenses) ...[
            const Divider(height: 1),
            InkWell(
              key: ValueKey('school-expense-row-${item.expenseId}'),
              onTap: () => onView(item),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
                child: _buildSchoolExpenseRow(item, compact: compact),
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _schoolExpenseColumns({
    required Widget expense,
    required List<Widget> amounts,
    required Widget status,
    required Widget date,
    required Widget actions,
  }) => Row(
    children: [
      Expanded(flex: 4, child: expense),
      for (final amount in amounts) Expanded(flex: 2, child: amount),
      Expanded(flex: 3, child: status),
      Expanded(flex: 2, child: date),
      SizedBox(width: 44, child: actions),
    ],
  );

  Widget _buildSchoolExpenseRow(_ExpenseRecord item, {required bool compact}) {
    final expense = _MainCell(
      title: item.description,
      subtitle: '${item.expenseId} · ${item.payee}',
    );
    final amounts = [
      _money(item.amount + item.momoFee),
      _money(item.refundedAmount),
      _money(item.accountingAmount),
    ];
    final status = _StatusPill(
      label: item.status.label,
      color: item.status.color,
    );
    final date = Text(_date(item.transactionDate));
    final actions = _expenseActions(item);

    if (!compact) {
      return _schoolExpenseColumns(
        expense: expense,
        amounts: [
          Text(amounts[0]),
          Text(amounts[1]),
          Text(amounts[2], style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
        status: Align(alignment: Alignment.centerLeft, child: status),
        date: date,
        actions: actions,
      );
    }
    const labels = ['Paid', 'Refunded', 'Net'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: expense),
            actions,
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            for (final (index, amount) in amounts.indexed)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    labels[index],
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    amount,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [status, date],
        ),
      ],
    );
  }
}

class _ExpenseTransactionHistory extends StatelessWidget {
  const _ExpenseTransactionHistory({
    required this.item,
    required this.requisition,
  });

  final _ExpenseRecord item;
  final String? requisition;

  @override
  Widget build(BuildContext context) {
    final method = item.recordedPaymentMethod ?? item.channel.label;
    final funding = item.source.label;
    final payee = item.payee == 'Not provided' ? null : item.payee;
    final corrections = <(DateTime, Widget)>[
      for (final refund in item.refunds)
        (
          refund.receivedDate,
          _ExpenseHistoryLine(
            title: 'Refund received',
            date: refund.receivedDate,
            amount: _money(refund.amount),
            reason: refund.reason,
            actor: refund.recordedBy,
            location:
                'Received into ${refund.destination} via ${refund.paymentMethod}',
            reference: [
              refund.refundId,
              if (refund.reference.isNotEmpty) 'Receipt ${refund.reference}',
            ].join(' · '),
          ),
        ),
      for (final reversal in item.reversals)
        (
          reversal.decidedAt ?? reversal.requestedAt,
          _ExpenseHistoryLine(
            title: 'Reversal · ${reversal.status.label}',
            date: reversal.requestedAt,
            amount: reversal.status == _ExpenseReversalStatus.approved
                ? _money(reversal.amount)
                : 'Requested ${_money(reversal.amount)}',
            reason: [
              reversal.reasonLabel,
              if (reversal.notes.trim().isNotEmpty) reversal.notes,
            ].join(' · '),
            actor: reversal.recordedBy,
            location: item.source == _ExpenseSource.pettyCash
                ? 'Accounting adjustment to petty cash'
                : 'Accounting adjustment to School expenses',
            reference: reversal.reference,
            detail: reversal.decidedAt == null
                ? 'Assigned approver · ${reversal.approver}'
                : 'Decision on ${_date(reversal.decidedAt!)}'
                      '${reversal.decidedBy == null ? '' : ' by ${reversal.decidedBy}'}',
          ),
        ),
    ]..sort((left, right) => left.$1.compareTo(right.$1));

    return Column(
      key: ValueKey('expense-transactions-${item.expenseId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ExpenseHistoryLine(
          title: 'Original payment',
          date: item.transactionDate,
          amount: _money(item.amount + item.momoFee),
          reason: item.notes,
          actor: item.recordedBy,
          location: [
            if (payee != null) 'Paid to $payee',
            payee == null ? 'Paid from $funding' : 'from $funding',
            'via $method',
          ].join(' '),
          reference: [
            item.expenseId,
            if (requisition != null) 'Requisition $requisition',
            if (item.receiptNumber.isNotEmpty) 'Receipt ${item.receiptNumber}',
            for (final receipt in item.purchase.receipts) receipt.receiptLabel,
          ].join(' · '),
          detail: item.momoFee > 0
              ? 'Includes ${_money(item.momoFee)} in payment fees.'
              : null,
        ),
        for (final (_, line) in corrections) ...[
          const Divider(height: 1),
          line,
        ],
      ],
    );
  }
}

class _ExpenseHistoryLine extends StatelessWidget {
  const _ExpenseHistoryLine({
    required this.title,
    required this.date,
    required this.amount,
    required this.reason,
    required this.actor,
    required this.location,
    required this.reference,
    this.detail,
  });

  final String title;
  final DateTime date;
  final String amount;
  final String reason;
  final String actor;
  final String location;
  final String reference;
  final String? detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(amount, style: const TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
        ),
        Text(
          '${_hasUsableDate(date) ? _date(date) : 'Date not recorded'} · $reference',
          style: const TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 4),
        Text(location),
        Text('Recorded by $actor'),
        if (detail != null) Text(detail!),
        Text(
          reason.trim().isEmpty ? 'Reason not recorded' : 'Reason · $reason',
        ),
      ],
    ),
  );
}

class _RefundTable extends StatelessWidget {
  const _RefundTable({required this.refunds, required this.onOpenExpense});

  final List<_RefundRecord> refunds;
  final ValueChanged<_RefundRecord> onOpenExpense;

  @override
  Widget build(BuildContext context) {
    if (refunds.isEmpty) {
      return const _EmptyState(
        icon: Icons.currency_exchange_outlined,
        title: 'No refunds found',
        subtitle:
            'Only refunds already received into School funds appear here.',
      );
    }
    return _TableShell(
      columns: const [
        'Refund',
        'Original expense',
        'Amount',
        'Received into',
        'Method / reference',
        'Date received',
        'Recorded by',
      ],
      rows: refunds
          .map(
            (item) => [
              _MainCell(title: item.refundId, subtitle: item.reason),
              TextButton(
                onPressed: () => onOpenExpense(item),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(displayPublicIds(item.originalExpenseId)),
                    Text(
                      item.originalDescription,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                _money(item.amount),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              Text(item.destination),
              _MainCell(title: item.paymentMethod, subtitle: item.reference),
              Text(_date(item.receivedDate)),
              Text(item.recordedBy),
            ],
          )
          .toList(),
    );
  }
}

class _RequisitionTable extends StatelessWidget {
  const _RequisitionTable({required this.requisitions, required this.onOpen});

  final List<_RequisitionRecord> requisitions;
  final ValueChanged<_RequisitionRecord> onOpen;

  @override
  Widget build(BuildContext context) {
    if (requisitions.isEmpty) {
      return const _EmptyState(
        icon: Icons.assignment_outlined,
        title: 'No requisitions found',
        subtitle: 'Create a requisition before recording school spending.',
      );
    }
    return _TableShell(
      columns: const [
        'Request',
        'Funding',
        'Requested / approved',
        'Status',
        'Requested',
        'Expires',
        'Actions',
      ],
      rows: requisitions
          .map(
            (item) => [
              _MainCell(
                title: item.title,
                subtitle: [
                  item.id,
                  if (item.payee != 'Not provided') item.payee,
                  if (item.isEmergency) 'Emergency verbal approval',
                  if (item.verbalApprover != null)
                    'Approved by ${item.verbalApprover}',
                ].join(' · '),
              ),
              Text(
                item.fundingUnselected
                    ? 'Choose funding'
                    : item.fundingSource.label,
              ),
              _MainCell(
                title: _money(item.requestedAmount),
                subtitle: item.approvedAmount == null
                    ? item.status == _RequisitionStatus.draft
                          ? 'Not submitted'
                          : item.isEmergency
                          ? 'Verbal approval recorded'
                          : 'Awaiting approval'
                    : 'Approved ${_money(item.approvedAmount!)}',
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _StatusPill(
                    label: item.status.label,
                    color: item.status.color,
                  ),
                  if (item.isEmergency)
                    const _StatusPill(
                      label: 'Emergency',
                      color: AppColors.amber,
                    ),
                ],
              ),
              Text(_date(item.requestedAt)),
              Text(_requisitionExpiryLabel(item.expiresAt)),
              SizedBox(
                width: item.status == _RequisitionStatus.draft ? 168 : 104,
                child: OutlinedButton.icon(
                  onPressed: () => onOpen(item),
                  icon: const Icon(Icons.open_in_new_outlined, size: 16),
                  label: Text(
                    item.status == _RequisitionStatus.draft
                        ? 'Continue editing'
                        : 'Open',
                  ),
                ),
              ),
            ],
          )
          .toList(),
    );
  }
}

class _ExpenseSortHeader extends StatelessWidget {
  const _ExpenseSortHeader({
    required this.label,
    required this.field,
    required this.activeField,
    required this.ascending,
    required this.onSort,
  });

  final String label;
  final _ExpenseSortField field;
  final _ExpenseSortField activeField;
  final bool ascending;
  final ValueChanged<_ExpenseSortField> onSort;

  @override
  Widget build(BuildContext context) {
    final active = field == activeField;
    return InkWell(
      key: ValueKey('expense-sort-${field.name}'),
      onTap: () => onSort(field),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label.toUpperCase(),
                style: TextStyle(
                  color: active ? AppColors.green : AppColors.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .7,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              active
                  ? ascending
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded
                  : Icons.unfold_more_rounded,
              size: 14,
              color: active ? AppColors.green : AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _TableShell extends StatelessWidget {
  const _TableShell({
    required this.columns,
    required this.rows,
    this.customHeaders = const {},
  });

  final List<String> columns;
  final List<List<Widget>> rows;
  final Map<int, Widget> customHeaders;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = constraints.maxWidth < 980
            ? 980.0
            : constraints.maxWidth;
        return SingleChildScrollView(
          key: const ValueKey('finance-table-horizontal-scroll'),
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(14),
              ),
              clipBehavior: Clip.antiAlias,
              child: Table(
                columnWidths: {
                  for (var i = 0; i < columns.length; i++)
                    i: i == 0
                        ? const FlexColumnWidth(2.4)
                        : const FlexColumnWidth(),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: Color(0xFFF8FAFA)),
                    children: columns.indexed
                        .map(
                          (entry) => Padding(
                            padding: const EdgeInsets.all(14),
                            child:
                                customHeaders[entry.$1] ??
                                Text(
                                  entry.$2.toUpperCase(),
                                  style: const TextStyle(
                                    color: AppColors.muted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: .7,
                                  ),
                                ),
                          ),
                        )
                        .toList(),
                  ),
                  for (final row in rows)
                    TableRow(
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: AppColors.border),
                        ),
                      ),
                      children: row
                          .map(
                            (cell) => Padding(
                              padding: const EdgeInsets.all(14),
                              child: cell,
                            ),
                          )
                          .toList(),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final heading = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ],
              ],
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (constraints.maxWidth < 560) ...[
                  heading,
                  if (trailing != null) ...[
                    const SizedBox(height: 12),
                    trailing!,
                  ],
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: heading),
                      if (trailing != null) trailing!,
                    ],
                  ),
                const SizedBox(height: 16),
                child,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CompactMetricCard extends StatelessWidget {
  const _CompactMetricCard({
    required this.width,
    required this.title,
    required this.value,
    required this.subtitle,
  });

  final double width;
  final String title;
  final String value;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF4FAF9),
          border: Border.all(color: const Color(0xFFCDE7E3)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              displayPublicIds(value),
              style: const TextStyle(
                color: AppColors.text,
                fontSize: 23,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(subtitle, style: const TextStyle(color: AppColors.muted)),
          ],
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.active,
    required this.onTap,
    this.badgeCount = 0,
    this.badgeMessage,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final int badgeCount;
  final String? badgeMessage;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: active ? AppColors.green : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: active ? Colors.white : AppColors.muted,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 8),
              Tooltip(
                key: ValueKey('expense-tab-badge-$label'),
                message: badgeMessage ?? _defaultPendingMessage(badgeCount),
                child: Semantics(
                  label: badgeMessage ?? _defaultPendingMessage(badgeCount),
                  excludeSemantics: true,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 22,
                      minHeight: 22,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: active ? Colors.white : const Color(0xFF006257),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      style: TextStyle(
                        color: active ? const Color(0xFF006257) : Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _defaultPendingMessage(int count) =>
      '$count ${count == 1 ? 'item' : 'items'} pending';
}

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.width,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final double width;
  final T value;
  final List<T> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<T>(
        value: value,
        isExpanded: true,
        decoration: const InputDecoration(
          contentPadding: EdgeInsets.symmetric(horizontal: 14),
        ),
        items: items
            .map(
              (item) => DropdownMenuItem<T>(value: item, child: Text('$item')),
            )
            .toList(),
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.titleStyle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final TextStyle? titleStyle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 520;
            final leading = Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor),
            );
            final details = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style:
                      titleStyle ??
                      const TextStyle(
                        color: AppColors.text,
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 4),
                Text(subtitle, style: const TextStyle(color: AppColors.muted)),
              ],
            );
            final content = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(child: details),
                if (!compact && trailing != null) ...[
                  const SizedBox(width: 12),
                  trailing!,
                ],
              ],
            );
            if (!compact || trailing == null) return content;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                content,
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerRight, child: trailing!),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MainCell extends StatelessWidget {
  const _MainCell({
    super.key,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: onTap == null ? AppColors.text : AppColors.green,
            decoration: onTap == null ? null : TextDecoration.underline,
            decorationColor: onTap == null
                ? null
                : AppColors.green.withValues(alpha: .45),
          ),
        ),
        const SizedBox(height: 4),
        Text(subtitle, style: const TextStyle(color: AppColors.muted)),
      ],
    );
    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: content,
      ),
    );
  }
}

class _ReadOnlyRow extends StatelessWidget {
  const _ReadOnlyRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: AppColors.muted)),
          ),
          const SizedBox(width: 16),
          Flexible(
            child: Text(
              displayPublicIds(value),
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _LedgerPagination extends StatelessWidget {
  const _LedgerPagination({
    this.keyPrefix,
    required this.page,
    required this.totalItems,
    required this.pageSize,
    required this.onPrevious,
    required this.onNext,
  });

  final String? keyPrefix;
  final int page;
  final int totalItems;
  final int pageSize;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final first = totalItems == 0 ? 0 : page * pageSize + 1;
    final last = (page + 1) * pageSize > totalItems
        ? totalItems
        : (page + 1) * pageSize;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          Text(
            totalItems == 0
                ? 'No records'
                : 'Showing $first-$last of $totalItems',
            style: const TextStyle(color: AppColors.muted),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: keyPrefix == null ? null : ValueKey('$keyPrefix-previous'),
                onPressed: onPrevious,
                icon: const Icon(Icons.chevron_left),
                label: const Text('Previous'),
              ),
              OutlinedButton.icon(
                key: keyPrefix == null ? null : ValueKey('$keyPrefix-next'),
                onPressed: onNext,
                icon: const Icon(Icons.chevron_right),
                label: const Text('Next'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.muted,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              displayPublicIds(value),
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppColors.text,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoActionRow extends StatelessWidget {
  const _InfoActionRow({
    required this.label,
    required this.actionLabel,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final String actionLabel;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.muted,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          TextButton.icon(
            onPressed: onPressed,
            icon: Icon(icon, size: 16),
            label: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}

class _TransferDirectionChoice extends StatelessWidget {
  const _TransferDirectionChoice({
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.green : AppColors.muted;
    return Material(
      color: selected ? AppColors.greenSoft : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppColors.green : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle, color: AppColors.green),
            ],
          ),
        ),
      ),
    );
  }
}

class _TransferSummaryRow extends StatelessWidget {
  const _TransferSummaryRow({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: emphasize ? AppColors.text : AppColors.text,
      fontSize: emphasize ? 20 : 16,
      fontWeight: FontWeight.w900,
    );
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: emphasize ? AppColors.text : AppColors.muted,
              fontWeight: emphasize ? FontWeight.w900 : FontWeight.w700,
            ),
          ),
        ),
        Text(
          displayPublicIds(value),
          style: style.copyWith(
            color: emphasize ? AppColors.green : AppColors.text,
          ),
        ),
      ],
    );
  }
}

class _ReconciliationMetric extends StatelessWidget {
  const _ReconciliationMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayPublicIds(value),
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(label, style: const TextStyle(color: AppColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DateFilterButton extends StatelessWidget {
  const _DateFilterButton({
    required this.label,
    required this.date,
    required this.onPressed,
  });

  final String label;
  final DateTime? date;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        side: const BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Row(
        children: [
          const Icon(Icons.calendar_today_outlined, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: AppColors.muted, fontSize: 11),
                ),
                const SizedBox(height: 2),
                Text(date == null ? 'Any date' : _date(date!)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FinanceReportTable extends StatelessWidget {
  const _FinanceReportTable({
    super.key,
    required this.headers,
    required this.rows,
  });

  final List<String> headers;
  final List<List<String>> rows;

  static const _moneyColumns = {
    'Amount',
    'Fee',
    'Refunded',
    'Net spend',
    'Unit price',
    'Item total',
    'Qty',
    'Money in',
    'Money out',
    'Records',
  };

  DataCell _cell(
    BuildContext context,
    String heading,
    String value,
    String record,
  ) {
    const maxWidth = 220.0;
    return DataCell(
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: maxWidth),
        child: Builder(
          builder: (context) {
            final preview = Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            );
            final painter = TextPainter(
              text: TextSpan(
                text: value,
                style: DefaultTextStyle.of(context).style,
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 2,
              ellipsis: '…',
            )..layout(maxWidth: maxWidth);
            final truncated = painter.didExceedMaxLines;
            painter.dispose();
            if (!truncated) return preview;
            return InkWell(
              onTap: () => showDialog<void>(
                context: context,
                builder: (dialogContext) => FinanceFormDialog(
                  title: heading,
                  subtitle: record,
                  primaryLabel: 'Close',
                  showSecondaryAction: false,
                  onPrimary: () => Navigator.pop(dialogContext),
                  child: SelectableText(value),
                ),
              ),
              child: preview,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: constraints.maxWidth),
        child: DataTable(
          horizontalMargin: 12,
          columnSpacing: 18,
          dataRowMinHeight: 44,
          dataRowMaxHeight: 60,
          headingRowHeight: 42,
          headingRowColor: const WidgetStatePropertyAll(Color(0xFFF1F5F4)),
          columns: [
            for (final heading in headers)
              DataColumn(
                label: Text(heading),
                numeric: _moneyColumns.contains(heading),
              ),
          ],
          rows: [
            for (final row in rows)
              DataRow(
                cells: [
                  for (final (index, value) in row.indexed)
                    _cell(
                      context,
                      headers[index],
                      value,
                      headers.first == 'Report' ? row.first : row[1],
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({
    required this.icon,
    required this.color,
    required this.text,
    this.subdued = false,
  });

  final IconData icon;
  final Color color;
  final String text;
  final bool subdued;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: subdued ? .04 : .10),
        border: Border.all(color: color.withValues(alpha: subdued ? .14 : .25)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontWeight: subdued ? FontWeight.w400 : FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FormSection extends StatelessWidget {
  const _FormSection({
    required this.title,
    required this.child,
    this.flat = false,
  });

  final bool flat;

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (flat) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_PurchaseHeading(title), child],
      );
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: .8,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _TwoFields extends StatelessWidget {
  const _TwoFields({
    required this.left,
    required this.right,
    this.minimumWidth = 520,
  });

  final Widget left;
  final Widget right;
  final double minimumWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < minimumWidth) {
          return Column(children: [left, const SizedBox(height: 12), right]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 12),
            Expanded(child: right),
          ],
        );
      },
    );
  }
}

class _SegmentedChoice<T> extends StatelessWidget {
  const _SegmentedChoice({
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
  });

  final T value;
  final List<T> options;
  final String Function(T value) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final option in options)
          ChoiceChip(
            selected: option == value,
            label: Text(labelOf(option)),
            onSelected: (_) => onChanged(option),
            selectedColor: AppColors.greenSoft,
            side: BorderSide(
              color: option == value ? AppColors.green : AppColors.border,
            ),
            labelStyle: TextStyle(
              color: option == value ? AppColors.green : AppColors.muted,
              fontWeight: FontWeight.w800,
            ),
          ),
      ],
    );
  }
}

class _ExactReceiptConfirmation extends StatelessWidget {
  const _ExactReceiptConfirmation({
    super.key,
    required this.amount,
    required this.sender,
    this.requirePossession = false,
    required this.value,
    required this.onChanged,
  });

  final num amount;
  final String sender;
  final bool requirePossession;
  final bool value;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    value: value,
    onChanged: onChanged,
    title: Text(
      'I confirm that I received exactly ${_money(amount)} from $sender'
      '${requirePossession ? ' and that the money is now in my possession' : ''}.',
    ),
  );
}

class _DialogSummary extends StatelessWidget {
  const _DialogSummary({
    required this.title,
    required this.value,
    this.subtitle,
    this.color = AppColors.green,
  });

  final String title;
  final String value;
  final String? subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        border: Border.all(color: color.withValues(alpha: .28)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: color, fontWeight: FontWeight.w900),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          Text(
            displayPublicIds(value),
            textAlign: TextAlign.right,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w900,
              fontSize: 20,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 38),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFA),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(icon, color: AppColors.muted, size: 34),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              color: AppColors.text,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(color: AppColors.muted)),
        ],
      ),
    );
  }
}

class _SchoolExpenseSettings {
  const _SchoolExpenseSettings({
    required this.cycleId,
    required this.floatApprovedAmount,
    required this.floatCeiling,
    required this.floatThreshold,
    required this.autoApprovePettyCash,
    required this.autoApprovalLimit,
    required this.captureTransactionFees,
    required this.selfDisburse,
    required this.varianceTolerancePercent,
    required this.requisitionExpiryDays,
    required this.momoWalletNumber,
  });

  final int? cycleId;
  final double floatApprovedAmount;
  final double floatCeiling;
  final double floatThreshold;
  final bool autoApprovePettyCash;
  final double autoApprovalLimit;
  final bool captureTransactionFees;
  final bool selfDisburse;
  final double varianceTolerancePercent;
  final int requisitionExpiryDays;
  final String momoWalletNumber;

  factory _SchoolExpenseSettings.empty() => const _SchoolExpenseSettings(
    cycleId: null,
    floatApprovedAmount: 0,
    floatCeiling: 0,
    floatThreshold: 0,
    autoApprovePettyCash: false,
    autoApprovalLimit: 0,
    captureTransactionFees: false,
    selfDisburse: false,
    varianceTolerancePercent: 0,
    requisitionExpiryDays: 0,
    momoWalletNumber: '',
  );
}

class _PettyCashFloat {
  _PettyCashFloat({
    required this.cashBalance,
    required this.momoBalance,
    required this.status,
    this.cashAvailable,
    this.momoAvailable,
    this.cashReserved,
    this.momoReserved,
  });

  double cashBalance;
  double momoBalance;
  final double? cashAvailable;
  final double? momoAvailable;
  final double? cashReserved;
  final double? momoReserved;
  _FloatStatus status;

  factory _PettyCashFloat.empty() => _PettyCashFloat(
    cashBalance: 0,
    momoBalance: 0,
    status: _FloatStatus.inactive,
  );
}

class _ExpenseRecord {
  _ExpenseRecord({
    this.purchase = const _PurchaseDetails(),
    this.serverId,
    required this.expenseId,
    required this.description,
    required this.category,
    required this.payee,
    required this.recordedBy,
    required this.recordedPaymentMethod,
    required this.amount,
    required this.transactionDate,
    required this.source,
    required this.channel,
    required this.status,
    this.receiptNumber = '',
    this.receiptFileName = '',
    this.hasReceiptAttachment = false,
    this.notes = '',
    this.requisitionId,
    this.linkedExpenseId,
    this.requestedAmount,
    this.approvedAmount,
    this.momoFee = 0,
    this.isEmergency = false,
    _ExpenseApprovalStatus? approvalStatus,
    _VarianceStatus? varianceStatus,
    this.varianceExplanation = '',
    this.varianceReviewNotes = '',
    this.varianceOutcome,
    this.varianceReviewedAt,
    this.reversal,
  }) : approvalStatus =
           approvalStatus ??
           (status == _ExpenseStatus.pendingRatification
               ? _ExpenseApprovalStatus.pendingRatification
               : _ExpenseApprovalStatus.approved),
       varianceStatus =
           varianceStatus ??
           (status == _ExpenseStatus.pendingVarianceReview
               ? _VarianceStatus.pendingReview
               : _VarianceStatus.none);

  final int? serverId;
  final String expenseId;
  final _PurchaseDetails purchase;
  final String description;
  String get receiptSummary => purchase.receipts.isNotEmpty
      ? '${purchase.receipts.length} supplier receipts'
      : receiptNumber.isEmpty
      ? 'Not provided'
      : receiptNumber;
  final String category;
  final String payee;
  final String recordedBy;
  final String? recordedPaymentMethod;
  final double amount;
  final DateTime transactionDate;
  final _ExpenseSource source;
  final _PaymentChannel channel;
  _ExpenseStatus status;
  final String receiptNumber;
  final String receiptFileName;
  final bool hasReceiptAttachment;
  final String notes;
  final String? requisitionId;
  final String? linkedExpenseId;
  final double? requestedAmount;
  final double? approvedAmount;
  final double momoFee;
  final List<_RefundRecord> refunds = [];
  final List<_ExpenseReversal> reversals = [];
  double get refundedAmount =>
      refunds.fold<int>(
        0,
        (cents, refund) => cents + (refund.amount * 100).round(),
      ) /
      100;
  final bool isEmergency;
  _ExpenseApprovalStatus approvalStatus;
  _VarianceStatus varianceStatus;
  final String varianceExplanation;
  String varianceReviewNotes;
  String? varianceOutcome;
  DateTime? varianceReviewedAt;
  _ExpenseReversal? reversal;

  double get accountingAmount => status == _ExpenseStatus.reversed
      ? 0
      : (amount - refundedAmount).clamp(0, amount) + momoFee;
  double get varianceAmount =>
      (approvedAmount == null ? 0 : amount - approvedAmount!);
  String get varianceLabel {
    if (approvedAmount == null) return 'Not applicable';
    if (varianceAmount.abs() <= 0.005) return 'No difference';
    return '${varianceAmount > 0 ? '+' : '-'}${_money(varianceAmount.abs())}';
  }

  double get refundableAmount =>
      amount <= 0 ||
          status == _ExpenseStatus.reversed ||
          status == _ExpenseStatus.pendingReversal
      ? 0
      : (amount - refundedAmount).clamp(0, amount);
}

class _RefundRecord {
  const _RefundRecord({
    required this.serverId,
    required this.refundId,
    required this.originalTransactionId,
    required this.originalExpenseId,
    required this.originalDescription,
    required this.payee,
    required this.amount,
    required this.receivedDate,
    required this.academicTermId,
    required this.paymentMethod,
    required this.destination,
    required this.reference,
    required this.reason,
    required this.recordedBy,
  });

  final int? serverId;
  final String refundId;
  final int originalTransactionId;
  final String originalExpenseId;
  final String originalDescription;
  final String payee;
  final double amount;
  final DateTime receivedDate;
  final int? academicTermId;
  final String paymentMethod;
  final String destination;
  final String reference;
  final String reason;
  final String recordedBy;
}

class _ExpenseReversal {
  const _ExpenseReversal({
    required this.serverId,
    required this.reference,
    required this.parentTransactionId,
    required this.academicTermId,
    required this.amount,
    required this.reasonCode,
    required this.notes,
    required this.recordedBy,
    required this.status,
    required this.requester,
    required this.requesterUserId,
    required this.approver,
    required this.approverUserId,
    required this.decidedBy,
    required this.requestedAt,
    required this.decidedAt,
  });

  final int? serverId;
  final String reference;
  final int parentTransactionId;
  final int? academicTermId;
  final double amount;
  final String reasonCode;
  final String notes;
  final String recordedBy;
  final _ExpenseReversalStatus status;
  final String requester;
  final int? requesterUserId;
  final String approver;
  final int? approverUserId;
  final String? decidedBy;
  final DateTime requestedAt;
  final DateTime? decidedAt;

  String get reasonLabel => switch (reasonCode.toUpperCase()) {
    'DUPLICATE_ENTRY' => 'Duplicate entry',
    'NO_PAYMENT_MADE' => 'No payment was made',
    'WRONG_AMOUNT' => 'Wrong amount recorded',
    'WRONG_PAYMENT_SOURCE' => 'Wrong payment source',
    _ => 'Other recording error',
  };
}

class _RequisitionRecord {
  _RequisitionRecord({
    this.purchase = const _PurchaseDetails(),
    this.serverId,
    this.shopRefundId,
    this.advanceToRequester = false,
    this.pettyCashPocket,
    this.advanceDisburserId,
    this.advanceDisburserName,
    this.advanceChannel,
    this.advanceAmount,
    this.advanceReference,
    this.advanceReportedAmount,
    this.advanceChangeAmount,
    required this.id,
    required this.title,
    required this.category,
    required this.payee,
    required this.requestedBy,
    this.requesterUserId,
    this.approver,
    this.approverUserId,
    required this.requestedAmount,
    this.approvedAmount,
    required this.requestedAt,
    this.approvedAt,
    required this.updatedAt,
    required this.expiresAt,
    required this.status,
    required this.fundingSource,
    this.fundingUnselected = false,
    this.notes = '',
    this.isEmergency = false,
    this.verbalApprover,
  });

  final int? serverId;
  final int? shopRefundId;
  final _PurchaseDetails purchase;
  final bool advanceToRequester;
  final _PaymentChannel? pettyCashPocket;
  bool get isSchoolFundsAdvance =>
      advanceToRequester && fundingSource == _FundingSource.schoolFunds;
  final int? advanceDisburserId;
  final String? advanceDisburserName;
  final String? advanceChannel;
  final double? advanceAmount;
  final String? advanceReference;
  final double? advanceReportedAmount;
  final double? advanceChangeAmount;
  final String id;
  final String title;
  final String category;
  final String payee;
  final String requestedBy;
  final int? requesterUserId;
  final String? approver;
  final int? approverUserId;
  final double requestedAmount;
  double? approvedAmount;
  final DateTime requestedAt;
  final DateTime? approvedAt;
  final DateTime updatedAt;
  final DateTime expiresAt;
  _RequisitionStatus status;
  final _FundingSource fundingSource;
  final bool fundingUnselected;
  final String notes;
  final bool isEmergency;
  final String? verbalApprover;

  DateTime get decisionDate =>
      approvedAt ?? (_hasUsableDate(updatedAt) ? updatedAt : requestedAt);
  String get approvalDecisionLabel =>
      status == _RequisitionStatus.rejected ? 'Declined' : 'Approved';
}

class _TopUpRequest {
  _TopUpRequest({
    this.serverId,
    required this.requestId,
    required this.requestedAmount,
    this.approvedAmount,
    required this.requestedAt,
    required this.expensesCount,
    required this.status,
    this.approvedAt,
    required this.updatedAt,
    this.confirmedAt,
    this.disbursedAt,
    this.actualReceived,
    this.transactions = const [],
    required this.requester,
    this.requesterUserId,
    this.approver,
    this.approverUserId,
    this.disburser,
    this.disburserUserId,
    this.receiver,
    this.receiverUserId,
    this.cashAmount,
    this.momoAmount,
    this.momoWalletNumber,
  });

  final int? serverId;
  final String requestId;
  final double requestedAmount;
  double? approvedAmount;
  final DateTime requestedAt;
  final int expensesCount;
  _TopUpStatus status;
  DateTime? approvedAt;
  final DateTime updatedAt;
  DateTime? confirmedAt;
  final DateTime? disbursedAt;
  double? actualReceived;
  final List<_TopUpTransaction> transactions;
  final String requester;
  final int? requesterUserId;
  final String? approver;
  final int? approverUserId;
  final String? disburser;
  final int? disburserUserId;
  final String? receiver;
  final int? receiverUserId;
  final double? cashAmount;
  final double? momoAmount;
  final String? momoWalletNumber;

  DateTime get decisionDate =>
      approvedAt ?? (_hasUsableDate(updatedAt) ? updatedAt : requestedAt);
  String get approvalDecisionLabel =>
      status == _TopUpStatus.declined ? 'Declined' : 'Approved';
}

class _FinanceActor {
  const _FinanceActor({
    required this.id,
    required this.name,
    required this.username,
    required this.role,
  });
  final int id;
  final String name;
  final String username;
  final String role;
}

class _FinanceHistoryEntry {
  const _FinanceHistoryEntry({
    required this.eventType,
    required this.author,
    required this.note,
    required this.amount,
    required this.createdAt,
  });

  final String eventType;
  final String author;
  final String note;
  final double? amount;
  final DateTime createdAt;

  String requisitionSubtitle(_RequisitionRecord requisition) {
    switch (eventType.toUpperCase()) {
      case 'ADVANCE_CHANGE_REPORTED':
        return _changeDetails(requisition.requestedBy);
      case 'ADVANCE_CHANGE_RETURNED':
      case 'ADVANCE_CHANGE_DISCREPANCY':
        return _changeDetails(requisition.advanceDisburserName);
      default:
        return '$author · ${_dateTime(createdAt)}${amount == null ? '' : ' · ${_money(amount!)}'}${note.isEmpty ? '' : '\n$note'}';
    }
  }

  String _changeDetails(String? name) {
    final person = name == null || name == 'Not provided' ? author : name;
    return [
      person,
      if (amount != null) _money(amount!),
      if (_hasUsableDate(createdAt)) _dateTime(createdAt, includeSeconds: true),
    ].join(' · ');
  }

  String get label => switch (eventType.toUpperCase()) {
    'ADVANCE_CHANGE_DUE' => 'Change due',
    'ADVANCE_CHANGE_REPORTED' => 'Requester confirmed handover',
    'ADVANCE_CHANGE_DISCREPANCY' => 'Disburser reported a discrepancy',
    'ADVANCE_CHANGE_RETURNED' => 'Disburser confirmed receipt',
    'CREATED' => 'Request created',
    'SETTINGS_CREATED' => 'Settings created',
    'SETTINGS_UPDATED' => 'Settings updated',
    'SUBMITTED' => 'Submitted for approval',
    'APPROVED' => 'Approved',
    'AUTO_APPROVED' => 'Automatically approved',
    'CHANGES_REQUESTED' => 'Changes requested',
    'EDIT_STARTED' => 'Returned to draft for editing',
    'DRAFT_UPDATED' => 'Draft updated',
    'VARIANCE_ACCEPTED' => 'Variance accepted',
    'VARIANCE_CORRECTION_REQUESTED' => 'Correction requested',
    'VARIANCE_ESCALATED' => 'Escalated to follow-up',
    'DECLINED' => 'Declined',
    'APPROVAL_REVOKED' => 'Approval revoked',
    'CANCELLED' => 'Cancelled by requester',
    _ => 'Note added',
  };

  IconData get icon => switch (eventType.toUpperCase()) {
    'ADVANCE_CHANGE_REPORTED' => Icons.outbox_outlined,
    'ADVANCE_CHANGE_DISCREPANCY' => Icons.warning_amber_outlined,
    'ADVANCE_CHANGE_RETURNED' => Icons.check_circle_outline,
    'APPROVED' || 'AUTO_APPROVED' => Icons.check_circle_outline,
    'SETTINGS_CREATED' || 'SETTINGS_UPDATED' => Icons.settings_outlined,
    'VARIANCE_ACCEPTED' => Icons.check_circle_outline,
    'VARIANCE_CORRECTION_REQUESTED' => Icons.edit_note_outlined,
    'VARIANCE_ESCALATED' => Icons.outbound_outlined,
    'DECLINED' || 'APPROVAL_REVOKED' || 'CANCELLED' => Icons.cancel_outlined,
    'CHANGES_REQUESTED' ||
    'EDIT_STARTED' ||
    'DRAFT_UPDATED' => Icons.edit_note_outlined,
    'SUBMITTED' => Icons.outbox_outlined,
    _ => Icons.history_outlined,
  };

  Color get color => switch (eventType.toUpperCase()) {
    'ADVANCE_CHANGE_RETURNED' => AppColors.green,
    'ADVANCE_CHANGE_DISCREPANCY' => AppColors.red,
    'APPROVED' || 'AUTO_APPROVED' || 'VARIANCE_ACCEPTED' => AppColors.green,
    'VARIANCE_CORRECTION_REQUESTED' => AppColors.amber,
    'VARIANCE_ESCALATED' => AppColors.red,
    'SETTINGS_CREATED' || 'SETTINGS_UPDATED' => AppColors.blue,
    'DECLINED' || 'APPROVAL_REVOKED' || 'CANCELLED' => AppColors.red,
    'CHANGES_REQUESTED' => AppColors.amber,
    'EDIT_STARTED' || 'DRAFT_UPDATED' => AppColors.blue,
    _ => AppColors.blue,
  };
}

class _TopUpEvent {
  const _TopUpEvent({
    required this.type,
    required this.actor,
    required this.at,
    this.note,
    this.cash,
    this.momo,
    this.wallet,
    this.reference,
  });
  final String type;
  final String actor;
  final DateTime at;
  final String? note;
  final double? cash;
  final double? momo;
  final String? wallet;
  final String? reference;
}

class _TopUpTransaction {
  const _TopUpTransaction({
    required this.transactionId,
    required this.description,
    required this.category,
    required this.amount,
    required this.date,
  });

  final String transactionId;
  final String description;
  final String category;
  final double amount;
  final DateTime date;
}

class _PocketTransfer {
  const _PocketTransfer({
    required this.id,
    required this.fromPocket,
    required this.toPocket,
    required this.amount,
    required this.fee,
    required this.reference,
    required this.date,
  });

  final String id;
  final String fromPocket;
  final String toPocket;
  final double amount;
  final double fee;
  final String reference;
  final DateTime date;
}

class _ReconciliationRecord {
  _ReconciliationRecord({
    this.serverId,
    required this.reference,
    required this.requestedAt,
    required this.requestedBy,
    this.requestedByUserId,
    this.reviewedAt,
    this.reviewedBy,
    required this.assignedTo,
    required this.assignedToUserId,
    required this.reason,
    required this.status,
    this.expectedCash,
    this.expectedMomo,
    this.startedAt,
    this.startedBy,
    this.actualCash,
    this.actualMomo,
    this.confirmedAt,
    this.confirmedBy,
    this.notes = '',
    this.evidenceReference = '',
    this.varianceResolution = '',
    this.varianceResolvedAt,
    this.varianceResolvedBy,
  });

  final int? serverId;
  final String reference;
  final DateTime requestedAt;
  final String requestedBy;
  final int? requestedByUserId;
  final DateTime? reviewedAt;
  final String? reviewedBy;
  final String assignedTo;
  final int? assignedToUserId;
  double? expectedCash;
  double? expectedMomo;
  final String reason;
  _ReconciliationStatus status;
  DateTime? startedAt;
  String? startedBy;
  double? actualCash;
  double? actualMomo;
  DateTime? confirmedAt;
  String? confirmedBy;
  String notes;
  String evidenceReference;
  String varianceResolution;
  DateTime? varianceResolvedAt;
  String? varianceResolvedBy;

  String get statusLabel =>
      status == _ReconciliationStatus.varianceClosed &&
          varianceResolution.isEmpty
      ? 'Closed'
      : status.label;

  bool get hasSnapshot => expectedCash != null && expectedMomo != null;

  double get expectedTotal => (expectedCash ?? 0) + (expectedMomo ?? 0);

  double get actualTotal => (actualCash ?? 0) + (actualMomo ?? 0);

  double get totalVariance =>
      status == _ReconciliationStatus.requested ||
          status == _ReconciliationStatus.inProgress
      ? 0
      : actualTotal - expectedTotal;
}

class _FinancialFollowUp {
  _FinancialFollowUp({
    this.serverId,
    this.cycleId,
    required this.reference,
    required this.type,
    required this.relatedReference,
    required this.funding,
    this.relatedTransactionId,
    required this.owner,
    required this.amount,
    required this.createdAt,
    required this.summary,
    required this.status,
    this.dueDate,
    this.resolution,
  });

  final int? serverId;
  final int? cycleId;
  final String reference;
  final _FollowUpType type;
  final String relatedReference;
  final _FundingSource? funding;
  String get fundingLabel => funding?.label ?? 'Unconfirmed';
  final int? relatedTransactionId;
  final String owner;
  final double amount;
  final DateTime createdAt;
  final String summary;
  DateTime? dueDate;
  _FollowUpStatus status;
  final _FollowUpNote? resolution;

  bool get isClosed => status == _FollowUpStatus.closed;

  bool get isOverdue =>
      !isClosed && dueDate != null && dueDate!.isBefore(DateTime.now());
}

class _FollowUpNote {
  const _FollowUpNote({
    required this.author,
    required this.createdAt,
    required this.text,
  });

  final String author;
  final DateTime createdAt;
  final String text;
}

typedef _ReportTerm = ({String label, String? dates});

typedef _ReportPeriod = ({
  int? termId,
  bool closing,
  bool carriedForward,
  double balance,
  List<_ExpenseRecord> expenses,
  List<_RefundRecord> refunds,
  List<_ExpenseReversal> reversals,
  List<_RequisitionRecord> requisitions,
  List<_TopUpRequest> topUps,
  List<_PocketTransfer> transfers,
  List<_ReconciliationRecord> reconciliations,
  List<_FinancialFollowUp> followUps,
  List<Map<String, dynamic>> openingBalances,
});

class _FinanceReportData {
  const _FinanceReportData({
    required this.type,
    required this.title,
    required this.description,
    required this.headers,
    required this.rows,
    required this.totalLabel,
    required this.totalValue,
    this.itemCents = const {},
  });

  factory _FinanceReportData.auditPack() => const _FinanceReportData(
    type: _FinanceReportType.auditPack,
    title: 'Finance audit pack',
    description: 'Consolidated finance reports for the selected term.',
    headers: [],
    rows: [],
    totalLabel: 'Reports included',
    totalValue: 0,
  );

  final _FinanceReportType type;
  final String title;
  final String description;
  final List<String> headers;
  final List<List<String>> rows;
  final String totalLabel;
  final double totalValue;
  final Map<List<String>, int> itemCents;

  _FinanceReportData copyWithRows(List<List<String>> filteredRows) {
    return _FinanceReportData(
      type: type,
      title: title,
      description: description,
      headers: headers,
      rows: filteredRows,
      totalLabel: totalLabel,
      totalValue: type == _FinanceReportType.items
          ? filteredRows.fold<int>(0, (total, row) => total + itemCents[row]!) /
                100
          : totalValue,
      itemCents: itemCents,
    );
  }
}

class _FinanceReportLine {
  const _FinanceReportLine({required this.date, required this.cells});

  final DateTime date;
  final List<String> cells;
}

enum _FinanceReportType {
  expenses('Expense register', 'expense-register'),
  items('Purchase items', 'purchase-items'),
  pettyCash('Petty cash ledger', 'petty-cash-ledger'),
  controls('Approvals & exceptions', 'approvals-and-exceptions'),
  corrections('Refunds & reversals', 'refunds-and-reversals'),
  auditPack('Audit pack', 'finance-audit-pack');

  const _FinanceReportType(this.label, this.fileStem);
  final String label;
  final String fileStem;
}

enum _ExpenseTab {
  overview('Overview'),
  requisitions('Requisitions'),
  myExpenses('My Expenses'),
  schoolExpenses('School Expenses'),
  pettyCash('Petty Cash'),
  followUps('Financial follow-ups'),
  approvals('Approvals'),
  shopRefunds('Shop refunds'),
  reports('Reports'),
  history('Transaction history');

  const _ExpenseTab(this.label);
  final String label;
}

enum _PettyCashSection {
  workspace('Float & expenses'),
  reconciliations('Reconciliations');

  const _PettyCashSection(this.label);
  final String label;
}

enum _FinanceLedgerPage {
  topUps,
  topUpDetail,
  transfers,
  reconciliationDetail,
  refunds,
}

enum _ExpenseSource {
  pettyCash('Petty cash'),
  direct('School funds');

  const _ExpenseSource(this.label);
  final String label;
}

enum _ExpenseSortField { expense, amount, status, date }

enum _FundingSource {
  schoolFunds('School funds', 'SCHOOL_FUNDS'),
  pettyCash('Petty cash', 'PETTY_CASH');

  const _FundingSource(this.label, this.apiValue);
  final String label;
  final String apiValue;

  List<_PaymentChannel> get allowedChannels => switch (this) {
    _FundingSource.schoolFunds => const [
      _PaymentChannel.bankTransfer,
      _PaymentChannel.cheque,
      _PaymentChannel.directMomo,
      _PaymentChannel.schoolCash,
    ],
    _FundingSource.pettyCash => const [
      _PaymentChannel.floatCash,
      _PaymentChannel.floatMomo,
    ],
  };
}

enum _PaymentChannel {
  floatCash('Float - Cash', 'CASH'),
  floatMomo('Float - MoMo', 'MOMO'),
  schoolCash('Cash', 'SCHOOL_CASH'),
  directMomo('Direct MoMo', 'DIRECT_MOMO'),
  cheque('Cheque', 'CHEQUE'),
  bankTransfer('Bank transfer', 'BANK_TRANSFER');

  const _PaymentChannel(this.label, this.apiValue);
  final String label;
  final String apiValue;

  bool get isFloatPocket =>
      this == _PaymentChannel.floatCash || this == _PaymentChannel.floatMomo;

  bool get isMomo =>
      this == _PaymentChannel.floatMomo || this == _PaymentChannel.directMomo;
}

enum _ExpenseStatus {
  draft('Draft', AppColors.muted),
  approved('Approved', AppColors.green),
  pendingRatification('Pending ratification', AppColors.amber),
  pendingVarianceReview('Pending variance review', AppColors.amber),
  ratified('Ratified', AppColors.green),
  complete('Complete', AppColors.green),
  rejected('Rejected', AppColors.red),
  revoked('Revoked', AppColors.red),
  conflicted('Conflicted', AppColors.red),
  disputed('Disputed', AppColors.amber),
  pendingRefund('Pending refund', AppColors.amber),
  partiallyRefunded('Partially refunded', AppColors.blue),
  fullyRefunded('Fully refunded', AppColors.blue),
  pendingReversal('Pending reversal', AppColors.amber),
  reversed('Reversed', AppColors.red),
  cancelled('Cancelled', AppColors.muted),
  blocked('Blocked', AppColors.red);

  const _ExpenseStatus(this.label, this.color);
  final String label;
  final Color color;
}

enum _ExpenseReversalStatus {
  pending('Pending approval', AppColors.amber),
  approved('Approved', AppColors.green),
  declined('Declined', AppColors.red),
  cancelled('Cancelled', AppColors.muted);

  const _ExpenseReversalStatus(this.label, this.color);
  final String label;
  final Color color;
}

enum _ExpenseReversalReason {
  duplicate('DUPLICATE_ENTRY', 'Duplicate entry'),
  noPayment('NO_PAYMENT_MADE', 'No payment was made'),
  wrongAmount('WRONG_AMOUNT', 'Wrong amount recorded'),
  wrongSource('WRONG_PAYMENT_SOURCE', 'Wrong payment source'),
  other('OTHER_RECORDING_ERROR', 'Other recording error');

  const _ExpenseReversalReason(this.code, this.label);
  final String code;
  final String label;
}

enum _ExpenseApprovalStatus {
  approved('Approved'),
  pendingRatification('Pending ratification'),
  ratified('Ratified');

  const _ExpenseApprovalStatus(this.label);
  final String label;
}

enum _VarianceStatus {
  none('No variance'),
  pendingReview('Pending variance review'),
  correctionRequested('Correction requested'),
  escalated('Escalated for follow-up'),
  resolved('Resolved');

  const _VarianceStatus(this.label);
  final String label;
}

enum _VarianceOutcome {
  accept(
    'Accept variance',
    'Keep the actual expense and close the variance review.',
  ),
  escalate(
    'Escalate to follow-up',
    'Create a Financial Follow-up for Accounts or school leadership.',
  );

  const _VarianceOutcome(this.label, this.description);
  final String label;
  final String description;
}

enum _ExpenseAction { print, download, refund, reverse }

enum _TransferAction { view, print, download }

enum _AdvanceAction {
  approve('Approve and disburse'),
  release('Record disbursement'),
  receive('Confirm receipt'),
  correct('Resolve discrepancy'),
  reportChange('Report change returned'),
  confirmChange('Confirm change received');

  const _AdvanceAction(this.label);
  final String label;
}

enum _RequisitionStatus {
  draft('Draft', AppColors.blue),
  pending('Pending', AppColors.amber),
  awaitingRelease('Awaiting disbursement', Color(0xFF8A5100)),
  awaitingReceipt('Awaiting receipt confirmation', Color(0xFF8A5100)),
  disputed('Disbursement discrepancy', AppColors.red),
  awaitingSpend('Awaiting spend record', Color(0xFF8A5100)),
  changeDue('Change to return', Color(0xFF8A5100)),
  changeDisputed('Change discrepancy', AppColors.red),
  awaitingChangeConfirmation('Awaiting change confirmation', Color(0xFF8A5100)),
  approved('Awaiting payment', Color(0xFF8A5100)),
  rejected('Rejected', AppColors.red),
  cancelled('Cancelled', AppColors.muted),
  revised('Revised', AppColors.blue),
  expired('Expired', AppColors.red),
  fulfilled('Fulfilled', AppColors.green);

  const _RequisitionStatus(this.label, this.color);
  final String label;
  final Color color;
}

enum _TopUpStatus {
  pending('Pending', AppColors.amber),
  queried('Queried', AppColors.blue),
  declined('Declined', AppColors.red),
  approved('Approved', AppColors.green),
  disbursed('Disbursed', AppColors.purple),
  disputed('Problem reported', AppColors.red),
  corrected('Correction awaiting confirmation', AppColors.amber),
  cancelled('Cancelled', AppColors.muted),
  approvalRevoked('Approval revoked', AppColors.red),
  confirmed('Confirmed', AppColors.green),
  confirmedWithDiscrepancy('Confirmed with discrepancy', AppColors.red);

  const _TopUpStatus(this.label, this.color);
  final String label;
  final Color color;

  bool get isHistorical =>
      this == confirmed ||
      this == confirmedWithDiscrepancy ||
      this == declined ||
      this == cancelled ||
      this == approvalRevoked;
}

enum _ReconciliationStatus {
  requested('Requested', AppColors.amber),
  inProgress('In progress', AppColors.blue),
  awaitingReview('Awaiting administrator confirmation', AppColors.amber),
  confirmed('Confirmed', AppColors.green),
  varianceOpen('Variance needs review', AppColors.red),
  varianceClosed('Variance closed', AppColors.green);

  const _ReconciliationStatus(this.label, this.color);
  final String label;
  final Color color;
}

enum _FollowUpType {
  staffRecovery('Staff recovery'),
  missingReceipt('Missing receipt'),
  vendorRefund('Supplier refund due'),
  cashShortage('Cash shortage / loss'),
  unconfirmedTransfer('Unconfirmed MoMo'),
  cashSurplus('Cash surplus'),
  floatOverage('Float overage'),
  expenseVariance('Expense variance'),
  otherFinancialIssue('Other financial issue');

  const _FollowUpType(this.label);
  final String label;
}

enum _FollowUpStatus {
  open('Open', AppColors.amber),
  awaitingEvidence('Awaiting evidence', AppColors.blue),
  investigating('Under investigation', AppColors.purple),
  partiallyRecovered('Partially recovered', AppColors.amber),
  closed('Closed', AppColors.green);

  const _FollowUpStatus(this.label, this.color);
  final String label;
  final Color color;
}

enum _FloatStatus {
  inactive('Inactive'),
  active('Active'),
  pendingExcessReturn('Pending excess return'),
  closedForTerm('Closed for term');

  const _FloatStatus(this.label);
  final String label;
}

String _money(num value) {
  final sign = value < 0 ? '-' : '';
  final absolute = value.abs();
  final whole = absolute == absolute.roundToDouble();
  return '${sign}GH¢${absolute.toStringAsFixed(whole ? 0 : 2)}';
}

String _amountInput(double value) {
  if (value <= 0) return '';
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);
}

String? _termDates(DateTime? start, DateTime? end) {
  if (start == null || end == null || end.isBefore(start)) return null;
  if (start.year != end.year) return '${_date(start)} – ${_date(end)}';
  if (start.month != end.month) {
    return '${start.day} ${_months[start.month - 1]} – ${_date(end)}';
  }
  if (start.day == end.day) return _date(start);
  return '${start.day}–${_date(end)}';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _date(DateTime date) =>
    '${date.day} ${_months[date.month - 1]} ${date.year}';

String _dateTime(DateTime date, {bool includeSeconds = false}) {
  final hour = date.hour == 0
      ? 12
      : date.hour > 12
      ? date.hour - 12
      : date.hour;
  final minute = date.minute.toString().padLeft(2, '0');
  final seconds = includeSeconds
      ? ':${date.second.toString().padLeft(2, '0')}'
      : '';
  final period = date.hour >= 12 ? 'pm' : 'am';
  return '${_date(date)} · $hour:$minute$seconds $period';
}

bool _hasUsableDate(DateTime date) => date.millisecondsSinceEpoch > 0;

String _requisitionExpiryLabel(DateTime expiresAt) {
  if (!_hasUsableDate(expiresAt)) return 'Not set';
  final remaining = expiresAt.difference(DateTime.now());
  if (remaining <= Duration.zero) return '${_date(expiresAt)} · Expired';
  final days = (remaining.inMinutes / Duration.minutesPerDay).ceil();
  return '${_date(expiresAt)} · $days ${days == 1 ? 'day' : 'days'} left';
}

String _fileSizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kilobytes = bytes / 1024;
  if (kilobytes < 1024) return '${kilobytes.toStringAsFixed(1)} KB';
  return '${(kilobytes / 1024).toStringAsFixed(1)} MB';
}

String _receiptContentType(String fileName) {
  final normalized = fileName.toLowerCase();
  if (normalized.endsWith('.pdf')) return 'application/pdf';
  if (normalized.endsWith('.png')) return 'image/png';
  if (normalized.endsWith('.jpg') || normalized.endsWith('.jpeg')) {
    return 'image/jpeg';
  }
  return 'application/octet-stream';
}

int? _financeTransactionId(dynamic value) {
  if (value is num) return value.toInt();

  final map = _asMap(value);
  for (final key in const ['id', 'transactionId', 'expenseTransactionId']) {
    final id = _nullableServerId(map[key]);
    if (id != null) return id;
  }

  for (final key in const ['transaction', 'expense', 'data']) {
    final nested = map[key];
    if (nested is Map || nested is num) {
      final id = _financeTransactionId(nested);
      if (id != null) return id;
    }
  }
  return null;
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry('$key', item));
  }
  return const {};
}

List<dynamic> _pageContent(dynamic value) {
  if (value is List) return value;
  final map = _asMap(value);
  for (final key in const ['content', 'items', 'results', 'data']) {
    final candidate = map[key];
    if (candidate is List) return candidate;
  }
  return const [];
}

List<_FollowUpNote> _financeNotes(dynamic response) {
  return _pageContent(response).map((value) {
    final item = _asMap(value);
    return _FollowUpNote(
      author: _asText(item['author'], fallback: 'System'),
      createdAt: _asDate(item['createdAt']),
      text: _asText(item['note']),
    );
  }).toList();
}

String _asText(dynamic value, {String fallback = ''}) {
  if (value == null) return fallback;
  final text = '$value'.trim();
  return text.isEmpty || text == 'null' ? fallback : text;
}

String? _nullableText(dynamic value) {
  final text = _asText(value);
  return text.isEmpty ? null : text;
}

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(_asText(value)) ?? 0;
}

int? _nullableServerId(dynamic value) {
  final id = _asInt(value);
  return id > 0 ? id : null;
}

double _asDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(_asText(value).replaceAll(',', '')) ?? 0;
}

double? _nullableDouble(dynamic value) {
  if (value == null) return null;
  final text = _asText(value);
  if (text.isEmpty) return null;
  return _asDouble(value);
}

bool _asBool(dynamic value) {
  if (value is bool) return value;
  final text = _asText(value).toLowerCase();
  return text == 'true' || text == 'yes' || text == '1';
}

DateTime _asDate(dynamic value) =>
    _nullableDate(value) ?? DateTime.fromMillisecondsSinceEpoch(0);

DateTime? _nullableDate(dynamic value) {
  if (value is DateTime) return value;
  if (value is List && value.length >= 3) {
    final year = _asInt(value[0]);
    final month = _asInt(value[1]);
    final day = _asInt(value[2]);
    if (year > 0 && month > 0 && day > 0) {
      return DateTime(
        year,
        month,
        day,
        value.length > 3 ? _asInt(value[3]) : 0,
        value.length > 4 ? _asInt(value[4]) : 0,
        value.length > 5 ? _asInt(value[5]) : 0,
        value.length > 6 ? _asInt(value[6]) ~/ 1000 : 0,
      );
    }
  }
  final text = _asText(value);
  return text.isEmpty ? null : DateTime.tryParse(text);
}

_FloatStatus _floatStatus(dynamic value) {
  final status = _asText(value).toUpperCase();
  if (status.contains('EXCESS')) return _FloatStatus.pendingExcessReturn;
  if (status.contains('CLOSED')) return _FloatStatus.closedForTerm;
  if (status.contains('ACTIVE') || status.contains('OPEN')) {
    return _FloatStatus.active;
  }
  return _FloatStatus.inactive;
}

_ExpenseStatus _expenseStatus(dynamic value) {
  final status = _asText(value).toUpperCase();
  if (status == 'REVERSED') return _ExpenseStatus.reversed;
  if (status.contains('RATIFICATION')) {
    return _ExpenseStatus.pendingRatification;
  }
  if (status.contains('RATIFIED')) return _ExpenseStatus.ratified;
  if (status.contains('VARIANCE')) return _ExpenseStatus.pendingVarianceReview;
  if (status.contains('REJECT')) return _ExpenseStatus.rejected;
  if (status.contains('REVOK')) return _ExpenseStatus.revoked;
  if (status.contains('REFUND')) return _ExpenseStatus.pendingRefund;
  if (status.contains('CANCEL')) return _ExpenseStatus.cancelled;
  if (status.contains('BLOCK')) return _ExpenseStatus.blocked;
  if (status.contains('DRAFT')) return _ExpenseStatus.draft;
  if (status.contains('COMPLETE') || status.contains('RECORDED')) {
    return _ExpenseStatus.complete;
  }
  return _ExpenseStatus.approved;
}

_ExpenseReversalStatus _expenseReversalStatus(dynamic value) {
  final status = _asText(value).toUpperCase();
  if (status == 'COMPLETE' || status == 'COMPLETED' || status == 'APPROVED') {
    return _ExpenseReversalStatus.approved;
  }
  if (status == 'DECLINED' || status == 'REJECTED') {
    return _ExpenseReversalStatus.declined;
  }
  if (status == 'CANCELLED') return _ExpenseReversalStatus.cancelled;
  return _ExpenseReversalStatus.pending;
}

_PaymentChannel _paymentChannel(dynamic value, {String sourcePocket = ''}) {
  final channel = _asText(value).toUpperCase();
  if (channel == 'SCHOOL_CASH') return _PaymentChannel.schoolCash;
  if (channel.contains('CASH')) return _PaymentChannel.floatCash;
  if (channel.contains('MOMO') &&
      (channel.contains('FLOAT') || sourcePocket.contains('MOMO'))) {
    return _PaymentChannel.floatMomo;
  }
  if (channel.contains('MOMO')) return _PaymentChannel.directMomo;
  if (channel.contains('CHEQUE')) return _PaymentChannel.cheque;
  return _PaymentChannel.bankTransfer;
}

_FundingSource _fundingSource(dynamic value) {
  final source = _asText(value).toUpperCase();
  return source.contains('PETTY')
      ? _FundingSource.pettyCash
      : _FundingSource.schoolFunds;
}

_RequisitionStatus _requisitionStatus(dynamic value) {
  final status = _asText(value).toUpperCase();
  if (status == 'AWAITING_DISBURSEMENT') {
    return _RequisitionStatus.awaitingRelease;
  }
  if (status == 'AWAITING_ADVANCE_RECEIPT') {
    return _RequisitionStatus.awaitingReceipt;
  }
  if (status == 'DISBURSEMENT_DISPUTED') return _RequisitionStatus.disputed;
  if (status == 'CHANGE_DUE') return _RequisitionStatus.changeDue;
  if (status == 'CHANGE_DISPUTED') return _RequisitionStatus.changeDisputed;
  if (status == 'AWAITING_CHANGE_CONFIRMATION') {
    return _RequisitionStatus.awaitingChangeConfirmation;
  }
  if (status.contains('DRAFT')) return _RequisitionStatus.draft;
  if (status.contains('REJECT')) return _RequisitionStatus.rejected;
  if (status.contains('CANCEL') || status.contains('REVOK')) {
    return _RequisitionStatus.cancelled;
  }
  if (status.contains('EXPIRE')) return _RequisitionStatus.expired;
  if (status.contains('FULFIL') || status.contains('SPEND')) {
    return _RequisitionStatus.fulfilled;
  }
  if (status.contains('REVIS')) return _RequisitionStatus.revised;
  if (status.contains('APPROV')) return _RequisitionStatus.approved;
  return _RequisitionStatus.pending;
}

_TopUpStatus _topUpStatus(dynamic value) {
  final status = _asText(value).toUpperCase();
  if (status.contains('DISPUT')) return _TopUpStatus.disputed;
  if (status.contains('CORRECTION')) return _TopUpStatus.corrected;
  if (status.contains('CANCEL')) return _TopUpStatus.cancelled;
  if (status.contains('REVOK')) return _TopUpStatus.approvalRevoked;
  if (status.contains('DISCREP')) return _TopUpStatus.confirmedWithDiscrepancy;
  if (status.contains('CONFIRM')) return _TopUpStatus.confirmed;
  if (status.contains('DISBURS')) return _TopUpStatus.disbursed;
  if (status.contains('DECLIN') || status.contains('REJECT')) {
    return _TopUpStatus.declined;
  }
  if (status.contains('QUERY')) return _TopUpStatus.queried;
  if (status.contains('APPROV')) return _TopUpStatus.approved;
  return _TopUpStatus.pending;
}

_ReconciliationStatus _reconciliationStatus(dynamic value) {
  final status = _asText(value).toUpperCase();
  if (status == 'AWAITING_REVIEW') return _ReconciliationStatus.awaitingReview;
  if (status.contains('VARIANCE') && status.contains('CLOSED')) {
    return _ReconciliationStatus.varianceClosed;
  }
  if (status.contains('VARIANCE')) return _ReconciliationStatus.varianceOpen;
  if (status.contains('CONFIRM') || status.contains('CLOSED')) {
    return _ReconciliationStatus.confirmed;
  }
  if (status.contains('PROGRESS') || status.contains('START')) {
    return _ReconciliationStatus.inProgress;
  }
  return _ReconciliationStatus.requested;
}

_FollowUpType _followUpType(dynamic value) {
  final type = _asText(value).toUpperCase();
  if (type.contains('RECEIPT')) return _FollowUpType.missingReceipt;
  if (type.contains('REFUND')) return _FollowUpType.vendorRefund;
  if (type.contains('SHORT') || type.contains('LOSS')) {
    return _FollowUpType.cashShortage;
  }
  if (type.contains('TRANSFER')) return _FollowUpType.unconfirmedTransfer;
  if (type.contains('SURPLUS')) return _FollowUpType.cashSurplus;
  if (type.contains('OVERAGE')) return _FollowUpType.floatOverage;
  if (type.contains('VARIANCE')) return _FollowUpType.expenseVariance;
  if (type.contains('RECOVER') || type.contains('STAFF')) {
    return _FollowUpType.staffRecovery;
  }
  return _FollowUpType.otherFinancialIssue;
}

_FollowUpStatus _followUpStatus(dynamic value) {
  final status = _asText(value).toUpperCase();
  if (status.contains('CLOSED')) return _FollowUpStatus.closed;
  if (status.contains('PARTIAL')) return _FollowUpStatus.partiallyRecovered;
  if (status.contains('INVEST')) return _FollowUpStatus.investigating;
  if (status.contains('EVIDENCE')) return _FollowUpStatus.awaitingEvidence;
  return _FollowUpStatus.open;
}

String _reconciliationResolutionLabel(String value) {
  return switch (value.trim().toUpperCase()) {
    'RECOVER_FROM_STAFF' => 'Recover from staff / custodian',
    'WRITE_OFF' => 'Approved write-off',
    'CORRECT_ENTRY' => 'Correct the recorded entry',
    'EXCESS_RETURN' => 'Return excess funds',
    _ => value,
  };
}
