import '../../common/profile_photos.dart';
import 'dart:async';

import '../../common/public_id.dart';
import 'package:flutter/material.dart';

import '../../common/active_view_refresh.dart';
import '../../common/approver_picker.dart';
import '../../admissions/data/admissions_api_client.dart';
import '../../admissions/presentation/admissions_screen.dart';
import '../../admissions/presentation/admission_approver_dialog.dart';
import '../../admissions/presentation/student_record_changes.dart'
    show PendingStudentFiles, RecordChangeValue, StudentRecordChangeDetails;
import '../../fees/data/fee_api_client.dart';
import '../../expenses/data/finance_api_client.dart';
import '../../expenses/presentation/account_file_link.dart';
import '../../fees/domain/fee_models.dart';
import '../../fees/presentation/fee_adjustments_content.dart';
import '../../fees/presentation/waiver_applications_content.dart';
import '../../theme/app_theme.dart';
import '../data/approval_api_client.dart';
import '../domain/approval_models.dart';
import '../../leave/data/leave_api_client.dart';
import '../../leave/presentation/leave_management_screen.dart';
import '../../leave/presentation/leave_date_format.dart';
import '../../platform/presentation/document_opener.dart';
import '../../shop/presentation/stock_receipt_confirmation.dart';

Future<bool> showApprovalItemPanel({
  required BuildContext context,
  required ApprovalItem item,
  required Future<void> Function(String action, String reason) onAction,
  Future<void> Function(int receivedQuantity)? onConfirmStockReceipt,
  VoidCallback? onOpenSource,
  VoidCallback? onReload,
  ApprovalApiClient? correctionRepository,
  String? schoolId,
  AdmissionsApiClient? admissionsApi,
  bool canManageCorrection = false,
  bool fromHistory = false,
}) async {
  if (item.isAdmissionReview && !fromHistory) {
    final guardian =
        item.type.trim().toUpperCase() == 'GUARDIAN_ADMISSION' ||
        item.customGuardianId.isNotEmpty;
    final personId = guardian ? item.customGuardianId : item.customStudentId;
    try {
      if (schoolId == null || personId.isEmpty) {
        throw const AdmissionsApiException(
          'This request has no linked admission profile. Refresh the approvals list and try again.',
        );
      }
      final api =
          admissionsApi ??
          AdmissionsApiClient(
            accessToken: correctionRepository?.accessToken,
            onRefreshAccessToken: correctionRepository?.onRefreshAccessToken,
          );
      if (guardian) {
        await openGuardianProfile(
          context: context,
          api: api,
          school: schoolId,
          guardianId: personId,
        );
      } else {
        await openStudentAdmissionProfile(
          context: context,
          api: api,
          school: schoolId,
          studentId: personId,
          appliedAt: item.createdAt,
          submittedAt: item.submittedAt,
        );
      }
    } on AdmissionsApiException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
    if (!context.mounted) return false;
    onReload?.call();
    return true;
  }

  Widget panelContent(BuildContext panelContext) => _ApprovalPanel(
    item: item,
    onOpenSource: fromHistory && item.isAdmissionReview
        ? () {
            Navigator.pop(panelContext);
            showApprovalItemPanel(
              context: context,
              item: item,
              onAction: onAction,
              onConfirmStockReceipt: onConfirmStockReceipt,
              schoolId: schoolId,
              correctionRepository: correctionRepository,
              admissionsApi: admissionsApi,
            );
          }
        : onOpenSource == null
        ? null
        : () {
            Navigator.pop(
              panelContext,
              const _ApprovalPanelResult(openSource: true),
            );
          },
    onAction: onAction,
    onConfirmStockReceipt: onConfirmStockReceipt,
    onReload: onReload,
    correctionRepository: correctionRepository,
    schoolId: schoolId,
    canManageCorrection: canManageCorrection,
    fromHistory: fromHistory,
  );
  final _ApprovalPanelResult? result;
  if (item.type == 'WAIVER_APPLICATION') {
    if (correctionRepository == null || schoolId == null || schoolId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to load this application. Refresh the approvals list and try again.',
          ),
        ),
      );
      return false;
    }
    String? conflictMessage;
    final canDecide =
        !fromHistory && (item.canApprove || item.canReject || item.canWithdraw);
    final changed = await showWaiverApplicationDetails(
      context,
      schoolId: schoolId,
      termLabel: item.academicPeriod,
      loadApplication: () =>
          correctionRepository.getWaiverApplication(schoolId, item.entityId),
      approvalView: true,
      onDecision: canDecide
          ? (_, action, reason) async {
              try {
                await onAction(action, reason);
              } on ApprovalApiException catch (error) {
                if (!error.isConflict) rethrow;
                conflictMessage = error.message;
              }
            }
          : null,
    );
    result = _ApprovalPanelResult(
      reload: changed,
      conflictMessage: conflictMessage,
    );
  } else {
    result =
        item.type == 'STUDENT_TRANSFER' ||
            item.type == 'STUDENT_ITEM_QUANTITY_ADJUSTMENT'
        ? await showDialog<_ApprovalPanelResult>(
            context: context,
            builder: (panelContext) => Dialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 24,
              ),
              clipBehavior: Clip.antiAlias,
              child: panelContent(panelContext),
            ),
          )
        : await showModalBottomSheet<_ApprovalPanelResult>(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (panelContext) => Align(
              alignment: Alignment.centerRight,
              child: panelContent(panelContext),
            ),
          );
  }
  if (!context.mounted) return result?.reload == true;
  if (result?.openSource == true) {
    onOpenSource?.call();
    return result?.reload == true;
  }
  if (result?.reload == true) onReload?.call();
  if (result?.conflictMessage != null) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Request updated'),
        content: Text(
          '${result!.conflictMessage}\n\nThe approvals list has been refreshed.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
  return result?.reload == true;
}

/// Use the same detail views and actions from the approval list and the bell.
/// The caller must resolve the key against the current user's inbox first.
Future<void> openApprovalDetails({
  required BuildContext context,
  required ApprovalItem item,
  required String schoolId,
  required ApprovalApiClient repository,
  required bool assignedToMe,
  required bool fromHistory,
  required VoidCallback onReload,
  required ValueChanged<ApprovalInbox> onInboxChanged,
  ValueChanged<ApprovalItem>? onOpenSource,
  LeaveApiClient? leaveApi,
  AdmissionsApiClient? admissionsApi,
}) async {
  if (opensRequisition(
        item,
        assignedToMe: assignedToMe,
        fromHistory: fromHistory,
      ) &&
      onOpenSource != null) {
    onOpenSource(item);
    return;
  }

  Future<void> act(
    ApprovalItem request,
    String action,
    String reason, {
    int? receivedQuantity,
    bool? itemsInRecipientPossession,
  }) async {
    final inbox = await repository.performAction(
      schoolId: schoolId,
      item: request,
      action: action,
      reason: reason,
      itemsStillInIssuerCustody:
          request.type == 'SHOP_STOCK_HANDOVER' && action == 'CANCEL',
      receivedQuantity: receivedQuantity,
      itemsInRecipientPossession: itemsInRecipientPossession,
    );
    if (context.mounted) {
      if (request.type == 'PROFILE_PHOTO' && action == 'APPROVE') {
        refreshPortraits(context);
      }
      onInboxChanged(inbox);
    }
  }

  if (item.type == 'STAFF_LEAVE') {
    await showLeaveRequestDetails(
      context: context,
      requestId: item.entityId,
      api:
          leaveApi ??
          LeaveApiClient(
            schoolId: schoolId,
            accessToken: repository.accessToken,
            onRefreshAccessToken: repository.onRefreshAccessToken,
          ),
      readOnly: fromHistory,
      onChanged: () {
        if (context.mounted) onReload();
      },
    );
    if (context.mounted && !fromHistory) onReload();
    return;
  }
  await showApprovalItemPanel(
    context: context,
    item: item,
    onOpenSource: fromHistory && item.type == 'FEE_ADJUSTMENT'
        ? () => showFeeAdjustmentRecord(
            context,
            FeeApiClient(
              accessToken: repository.accessToken,
              onRefreshAccessToken: repository.onRefreshAccessToken,
            ),
            schoolId,
            item.entityId,
          )
        : onOpenSource == null
        ? null
        : () => onOpenSource(item),
    onAction: (action, reason) => act(item, action, reason),
    onConfirmStockReceipt: (quantity) => act(
      item,
      'ACCEPT',
      '',
      receivedQuantity: quantity,
      itemsInRecipientPossession: true,
    ),
    onReload: onReload,
    correctionRepository: repository,
    schoolId: schoolId,
    admissionsApi: admissionsApi,
    canManageCorrection: !fromHistory && assignedToMe,
    fromHistory: fromHistory,
  );
}

bool opensRequisition(
  ApprovalItem item, {
  required bool assignedToMe,
  required bool fromHistory,
}) =>
    !fromHistory &&
    assignedToMe &&
    item.type == 'FINANCE_REQUISITION' &&
    item.sourcePage == 'expenses' &&
    item.entityId > 0 &&
    (item.status == 'PENDING_APPROVAL' || item.status == 'PENDING');

class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({
    super.key,
    required this.schoolId,
    required this.repository,
    this.sharedInbox,
    this.loadInbox,
    this.onOpenSource,
    this.onInboxChanged,
    this.leaveApi,
    this.admissionsApi,
  });

  final String schoolId;
  final ApprovalApiClient repository;
  final Future<ApprovalInbox?>? sharedInbox;
  final Future<ApprovalInbox?> Function()? loadInbox;
  final ValueChanged<ApprovalItem>? onOpenSource;
  final ValueChanged<ApprovalInbox>? onInboxChanged;
  final LeaveApiClient? leaveApi;
  final AdmissionsApiClient? admissionsApi;

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  static const _pageSize = 8;

  late Future<ApprovalInbox> _future;
  int _inboxLoad = 0;
  bool _myApprovals = true;
  bool _showHistory = false;
  String _historyTerm = 'current';
  Future<ApprovalHistory>? _historyFuture;
  String _category = 'All';
  String _status = 'All';
  String _query = '';
  _ApprovalSortField _sortField = _ApprovalSortField.date;
  bool _sortAscending = false;
  int _page = 0;
  Timer? _recentRefresh;
  bool _openingItem = false;
  bool _checkingItem = false;

  @override
  void initState() {
    super.initState();
    _future = _load(sharedInbox: widget.sharedInbox);
  }

  @override
  void didUpdateWidget(covariant ApprovalsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sharedInbox != widget.sharedInbox ||
        oldWidget.schoolId != widget.schoolId) {
      _future = _load(sharedInbox: widget.sharedInbox);
      if (_showHistory && oldWidget.schoolId != widget.schoolId) {
        _historyFuture = widget.repository.getHistory(
          widget.schoolId,
          term: _historyTerm,
        );
      }
    }
  }

  @override
  void dispose() {
    _recentRefresh?.cancel();
    super.dispose();
  }

  Future<ApprovalInbox> _load({Future<ApprovalInbox?>? sharedInbox}) async {
    final load = ++_inboxLoad;
    final school = widget.schoolId;
    final repository = widget.repository;
    final shared = await sharedInbox;
    if (shared != null) return shared;
    final value =
        await widget.loadInbox?.call() ?? await repository.getInbox(school);
    if (mounted && load == _inboxLoad) widget.onInboxChanged?.call(value);
    return value;
  }

  void _markRefreshStarted() {
    _recentRefresh?.cancel();
    _recentRefresh = Timer(const Duration(milliseconds: 500), () {});
  }

  Future<void> _refresh({bool background = false}) async {
    if (background && (_openingItem || _recentRefresh?.isActive == true)) {
      return;
    }
    _markRefreshStarted();
    final next = _load();
    final history = _showHistory
        ? widget.repository.getHistory(widget.schoolId, term: _historyTerm)
        : null;
    setState(() {
      _future = next;
      _historyFuture = history;
    });
    try {
      await Future.wait([next, if (history != null) history]);
    } catch (_) {
      // The FutureBuilders display request failures and allow a retry.
    }
  }

  void _switchView(bool showHistory) {
    if (showHistory != _showHistory) {
      setState(() {
        _showHistory = showHistory;
        _category = 'All';
        _status = 'All';
        _query = '';
        _page = 0;
      });
    }
    _refresh();
  }

  void _changeHistoryTerm(String term) {
    _markRefreshStarted();
    setState(() {
      _historyTerm = term;
      _category = 'All';
      _status = 'All';
      _page = 0;
      _historyFuture = widget.repository.getHistory(
        widget.schoolId,
        term: term,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return ActiveViewRefresh(
      enabled: !_openingItem,
      onRefresh: () => _refresh(background: true),
      child: FutureBuilder<ApprovalInbox>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData && !snapshot.hasError) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _ErrorState(
              message: snapshot.error.toString(),
              onRetry: _refresh,
            );
          }
          final inbox = snapshot.data!;
          return FutureBuilder<ApprovalHistory>(
            future: _showHistory ? _historyFuture : null,
            builder: (context, history) => _buildList(
              context,
              inbox,
              _showHistory ? history : const AsyncSnapshot.nothing(),
            ),
          );
        },
      ),
    );
  }

  Widget _buildList(
    BuildContext context,
    ApprovalInbox inbox,
    AsyncSnapshot<ApprovalHistory> snapshot,
  ) {
    final history = snapshot.data;
    final myApprovals = !_showHistory && _myApprovals;
    final loadingHistory = _showHistory && !snapshot.hasData;
    final source = _showHistory
        ? history?.items ?? const <ApprovalItem>[]
        : (myApprovals ? inbox.myApprovals : inbox.myRequests)
              .where(
                (item) =>
                    item.pending ||
                    (!myApprovals &&
                        const {
                          'DRAFT',
                          'CHANGES_REQUESTED',
                          'NEEDS_REVISION',
                        }.contains(item.status)),
              )
              .toList();
    final terms = <String, String>{
      'current': 'Current term',
      'all': 'All terms',
      ...?history?.terms,
    };
    final categories = {
      'All',
      _category,
      ...source.map((item) => item.category),
    };
    final statuses = {
      if (_status != 'All') _status,
      ...source.map((item) => item.status),
    }.toList()..sort();
    final items = source.where((item) {
      final categoryMatches = _category == 'All' || item.category == _category;
      final statusMatches = _status == 'All' || item.status == _status;
      final q = _query.toLowerCase();
      final queryMatches =
          q.isEmpty ||
          item.title.toLowerCase().contains(q) ||
          item.subtitle.toLowerCase().contains(q) ||
          item.requesterName.toLowerCase().contains(q) ||
          item.approverName.toLowerCase().contains(q) ||
          item.academicPeriod.toLowerCase().contains(q) ||
          item.category.toLowerCase().contains(q) ||
          item.studentName.toLowerCase().contains(q) ||
          publicIdMatches(item.customStudentId, q) ||
          item.customGuardianId.toLowerCase().contains(q) ||
          item.entityId.toString() == q;
      return categoryMatches && statusMatches && queryMatches;
    }).toList();
    items.sort((left, right) {
      int result;
      switch (_sortField) {
        case _ApprovalSortField.request:
          result = left.title.toLowerCase().compareTo(
            right.title.toLowerCase(),
          );
          break;
        case _ApprovalSortField.details:
          result = left.subtitle.toLowerCase().compareTo(
            right.subtitle.toLowerCase(),
          );
          break;
        case _ApprovalSortField.category:
          result = left.category.toLowerCase().compareTo(
            right.category.toLowerCase(),
          );
          break;
        case _ApprovalSortField.person:
          final leftPerson = myApprovals
              ? left.requesterName
              : left.approverName;
          final rightPerson = myApprovals
              ? right.requesterName
              : right.approverName;
          result = leftPerson.toLowerCase().compareTo(
            rightPerson.toLowerCase(),
          );
          break;
        case _ApprovalSortField.date:
          result = _approvalItemDate(left).compareTo(_approvalItemDate(right));
          if (_showHistory) {
            result =
                (left.decidedAt ?? left.updatedAt ?? _approvalItemDate(left))
                    .compareTo(
                      right.decidedAt ??
                          right.updatedAt ??
                          _approvalItemDate(right),
                    );
          }
          break;
        case _ApprovalSortField.status:
          result = _statusText(
            left.status,
          ).compareTo(_statusText(right.status));
          break;
      }
      if (result == 0) result = left.key.compareTo(right.key);
      return _sortAscending ? result : -result;
    });
    final lastPage = items.isEmpty ? 0 : (items.length - 1) ~/ _pageSize;
    final page = _page > lastPage ? lastPage : _page;
    final firstItem = page * _pageSize;
    final pageItems = items.skip(firstItem).take(_pageSize).toList();
    return RefreshIndicator(
      onRefresh: () async => _refresh(),
      child: LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.all(constraints.maxWidth < 700 ? 16 : 28),
          children: [
            _Header(onRefresh: _refresh),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('To do'),
                  selected: !_showHistory,
                  onSelected: (_) => _switchView(false),
                ),
                ChoiceChip(
                  label: const Text('History'),
                  selected: _showHistory,
                  onSelected: (_) => _switchView(true),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (!_showHistory)
              _Summary(
                inbox: inbox,
                myApprovals: _myApprovals,
                onChanged: (value) {
                  setState(() {
                    _myApprovals = value;
                    _category = 'All';
                    _status = 'All';
                    _page = 0;
                  });
                  _refresh();
                },
              ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: constraints.maxWidth < 700
                      ? constraints.maxWidth
                      : 300,
                  child: TextFormField(
                    key: ValueKey(_showHistory),
                    initialValue: _query,
                    decoration: InputDecoration(
                      hintText: _showHistory
                          ? 'Search history'
                          : 'Search approvals',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                    onChanged: (value) => setState(() {
                      _query = value.trim();
                      _page = 0;
                    }),
                  ),
                ),
                if (_showHistory)
                  _Filter(
                    key: ValueKey('approval-term-$_historyTerm'),
                    label: 'Academic term',
                    value: terms.containsKey(_historyTerm)
                        ? _historyTerm
                        : 'current',
                    values: terms.keys.toList(),
                    labels: terms,
                    onChanged: _changeHistoryTerm,
                  ),
                _Filter(
                  key: ValueKey('approval-category-$_category'),
                  label: 'Category',
                  value: _category,
                  values: categories.toList(),
                  onChanged: (value) => setState(() {
                    _category = value;
                    _page = 0;
                  }),
                ),
                _Filter(
                  key: ValueKey('approval-status-$_status'),
                  label: 'Status',
                  value: _status,
                  values: ['All', ...statuses],
                  onChanged: (value) => setState(() {
                    _status = value;
                    _page = 0;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (_checkingItem)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Opening request…'),
              ),
            if (_showHistory && snapshot.hasError)
              _ErrorState(message: snapshot.error.toString(), onRetry: _refresh)
            else if (loadingHistory)
              const Center(child: CircularProgressIndicator())
            else if (items.isEmpty)
              _EmptyState(myApprovals: myApprovals, history: _showHistory)
            else
              _ApprovalTable(
                items: pageItems,
                totalItems: items.length,
                firstItem: firstItem,
                page: page,
                pageSize: _pageSize,
                myApprovals: myApprovals,
                history: _showHistory,
                sortField: _sortField,
                sortAscending: _sortAscending,
                onSort: (field) => setState(() {
                  if (_sortField == field) {
                    _sortAscending = !_sortAscending;
                  } else {
                    _sortField = field;
                    _sortAscending = true;
                  }
                  _page = 0;
                }),
                onPrevious: page == 0
                    ? null
                    : () => setState(() => _page = page - 1),
                onNext: page >= lastPage
                    ? null
                    : () => setState(() => _page = page + 1),
                onOpen: (item) => _openItem(context, item),
                onRequestAction: (item, action) => action == _RequestAction.view
                    ? _openItem(context, item)
                    : item.isAdmissionReview
                    ? _runAdmissionRequestAction(context, item, action)
                    : _runFinanceRequestAction(item, action),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openItem(BuildContext context, ApprovalItem item) async {
    if (_openingItem) return;
    if (opensRequisition(
          item,
          assignedToMe: _myApprovals,
          fromHistory: _showHistory,
        ) &&
        widget.onOpenSource != null) {
      // The destination checks the assignment. Skip the inbox refresh scheduled by this tap.
      _markRefreshStarted();
      widget.onOpenSource!(item);
      return;
    }
    final fromHistory = _showHistory;
    final schoolId = widget.schoolId;
    // These rows already include the details needed by the panel. Decisions
    // send the row's state token for server-side validation.
    final hasFeeStructureDetails =
        item.type == 'FEE_STRUCTURE' &&
        item.stateToken.isNotEmpty &&
        item.detailSections.any(
          (section) =>
              section.title == 'Fee items' && section.entries.isNotEmpty,
        );
    final hasHandoverDetails =
        item.type == 'SHOP_STOCK_HANDOVER' &&
        item.stateToken.isNotEmpty &&
        (item.stockHandoverQuantity ?? 0) > 0;
    final hasReturnDetails =
        const {
          'SHOP_CUSTOMER_RETURN',
          'SHOP_STAFF_RETURN',
        }.contains(item.type) &&
        item.detailSections.any((section) => section.entries.isNotEmpty) &&
        (item.stateToken.isNotEmpty ||
            (!item.canApprove && !item.canReject && !item.canWithdraw));
    final hasReadOnlyRequisitionDetails =
        item.type == 'FINANCE_REQUISITION' &&
        !item.canApprove &&
        !item.canReject &&
        !item.canWithdraw &&
        !item.canChangeApprover &&
        item.detailSections.any(
          (section) =>
              section.title == 'Requisition' && section.entries.isNotEmpty,
        );
    final canOpenImmediately =
        item.type == 'SCHOOL_MOVEMENT' ||
        item.type == 'SCHOOL_ACCOUNT' ||
        hasFeeStructureDetails ||
        hasHandoverDetails ||
        hasReturnDetails ||
        hasReadOnlyRequisitionDetails;
    setState(() {
      _openingItem = true;
      _checkingItem = !canOpenImmediately;
    });
    try {
      if (!canOpenImmediately) {
        await _refresh();
        if (!mounted ||
            !context.mounted ||
            fromHistory != _showHistory ||
            schoolId != widget.schoolId) {
          return;
        }
        try {
          final items = _showHistory
              ? (await _historyFuture!).items
              : [...(await _future).myApprovals, ...(await _future).myRequests];
          final current = items
              .where((entry) => entry.key == item.key)
              .firstOrNull;
          if (current == null) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'This request has been updated. Check History for its latest status.',
                  ),
                ),
              );
            }
            return;
          }
          item = current;
        } catch (_) {
          return;
        }
        if (!mounted || !context.mounted) return;
        setState(() => _checkingItem = false);
      }
      await openApprovalDetails(
        context: context,
        item: item,
        schoolId: schoolId,
        repository: widget.repository,
        assignedToMe: _myApprovals,
        fromHistory: fromHistory,
        leaveApi: widget.leaveApi,
        admissionsApi: widget.admissionsApi,
        onOpenSource: widget.onOpenSource,
        onReload: _refresh,
        onInboxChanged: _applyInbox,
      );
    } finally {
      if (mounted) {
        setState(() {
          _openingItem = false;
          _checkingItem = false;
        });
      }
    }
  }

  Future<void> _runAdmissionRequestAction(
    BuildContext context,
    ApprovalItem item,
    _RequestAction action,
  ) async {
    final api =
        widget.admissionsApi ??
        AdmissionsApiClient(
          accessToken: widget.repository.accessToken,
          onRefreshAccessToken: widget.repository.onRefreshAccessToken,
        );
    final school = widget.schoolId;
    final student = item.customStudentId;
    try {
      switch (action) {
        case _RequestAction.changeApprovers:
          final options = await api.getStudentAdmissionApprovers(
            school,
            student,
          );
          if (!context.mounted) return;
          final selected = await showAdmissionApproverPicker(
            context: context,
            options: options,
            changing: true,
          );
          if (selected == null || !context.mounted) return;
          await api.changeStudentAdmissionApprovers(
            school: school,
            studentId: student,
            approverIds: selected,
            reviewVersion: options.reviewVersion,
          );
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('Approvers updated.')));
          }
        case _RequestAction.withdraw:
          await showStudentRecordEditor(
            context: context,
            api: api,
            school: school,
            studentId: student,
            editApplication: true,
          );
        case _RequestAction.cancel:
        case _RequestAction.view:
          return;
      }
    } on AdmissionsApiException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) _refresh();
    }
  }

  Future<void> _runFinanceRequestAction(
    ApprovalItem item,
    _RequestAction action,
  ) async {
    try {
      final changing = action == _RequestAction.changeApprovers;
      List<FeeAdjustmentApprover>? approvers;
      if (changing) {
        final api = FeeApiClient(
          accessToken: widget.repository.accessToken,
          onRefreshAccessToken: widget.repository.onRefreshAccessToken,
        );
        final options = await api.getFeeAdjustmentApprovers(widget.schoolId);
        approvers = options
            .where((option) => option.id != item.assignedApproverId)
            .toList();
        if (approvers.isEmpty) {
          throw const FeeApiException(
            'No other eligible approvers are available.',
          );
        }
      }
      if (!mounted) return;
      final result = await showDialog<({String reason, int? approverId})>(
        context: context,
        builder: (context) =>
            _FinanceRequestDialog(title: item.title, approvers: approvers),
      );
      if (result == null || !mounted) return;
      await _act(
        item,
        changing ? 'REASSIGN' : 'CANCEL',
        result.reason,
        approverId: result.approverId,
      );
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(changing ? 'Approver changed.' : 'Request cancelled.'),
        ),
      );
    } on FeeApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on ApprovalApiException catch (error) {
      if (!mounted) return;
      if (error.isConflict) _refresh();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _act(
    ApprovalItem item,
    String action,
    String reason, {
    int? approverId,
  }) async {
    final inbox = await widget.repository.performAction(
      schoolId: widget.schoolId,
      item: item,
      action: action,
      reason: reason,
      approverId: approverId,
    );
    if (mounted && item.type == 'PROFILE_PHOTO' && action == 'APPROVE') {
      refreshPortraits(context);
    }
    _applyInbox(inbox);
  }

  void _applyInbox(ApprovalInbox inbox) {
    if (!mounted) return;
    ++_inboxLoad;
    setState(() {
      _future = Future.value(inbox);
    });
    widget.onInboxChanged?.call(inbox);
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onRefresh});
  final VoidCallback onRefresh;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Requests & Approvals',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
          ],
        ),
      ),
      IconButton.filledTonal(
        onPressed: onRefresh,
        tooltip: 'Refresh',
        icon: const Icon(Icons.refresh_rounded),
      ),
    ],
  );
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.inbox,
    required this.myApprovals,
    required this.onChanged,
  });
  final ApprovalInbox inbox;
  final bool myApprovals;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 12,
    children: [
      _SummaryCard(
        selected: myApprovals,
        icon: Icons.approval_outlined,
        title: 'My approvals',
        count: inbox.pendingMyApproval,
        caption: 'Waiting for your action',
        onTap: () => onChanged(true),
      ),
      _SummaryCard(
        selected: !myApprovals,
        icon: Icons.outbox_outlined,
        title: 'My requests',
        count: inbox.pendingMyRequests,
        caption: 'Still awaiting completion',
        onTap: () => onChanged(false),
      ),
    ],
  );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.count,
    required this.caption,
    required this.onTap,
  });
  final bool selected;
  final IconData icon;
  final String title;
  final int count;
  final String caption;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 280,
    child: Material(
      color: selected ? AppColors.green.withValues(alpha: .08) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? AppColors.green : AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: selected
                    ? AppColors.green
                    : const Color(0xFFE9F2F0),
                foregroundColor: selected ? Colors.white : AppColors.green,
                child: Icon(icon),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      caption,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  color: selected ? AppColors.green : AppColors.navy,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Filter extends StatelessWidget {
  const _Filter({
    super.key,
    required this.label,
    this.labels = const {},
    required this.value,
    required this.values,
    required this.onChanged,
  });
  final String label;
  final Map<String, String> labels;
  final String value;
  final List<String> values;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 210,
    child: DropdownButtonFormField<String>(
      value: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: values
          .map(
            (item) => DropdownMenuItem(
              value: item,
              child: Text(
                labels[item] ??
                    (label == 'Category'
                        ? item == 'All'
                              ? 'All categories'
                              : item
                        : _statusText(item)),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: (value) {
        if (value != null) onChanged(value);
      },
    ),
  );
}

enum _ApprovalSortField { request, details, category, person, date, status }

enum _RequestAction { view, changeApprovers, withdraw, cancel }

bool _isFinanceRequest(ApprovalItem item) =>
    item.type == 'FEE_ADJUSTMENT' || item.type == 'PAYMENT_REVERSAL';

bool _hasRequestActions(ApprovalItem item, bool myApprovals, bool history) {
  if (history || myApprovals) return false;
  if (_isFinanceRequest(item)) {
    return item.canChangeApprover || item.canWithdraw;
  }
  return item.type == 'STUDENT_ADMISSION' &&
      item.customStudentId.isNotEmpty &&
      item.pending &&
      item.canWithdraw;
}

class _RequestMenu extends StatelessWidget {
  const _RequestMenu({required this.item, required this.onSelected});

  final ApprovalItem item;
  final ValueChanged<_RequestAction> onSelected;

  @override
  Widget build(BuildContext context) {
    final admission = item.isAdmissionReview;
    return PopupMenuButton<_RequestAction>(
      tooltip: 'More request actions',
      icon: const Icon(Icons.more_vert_rounded, color: AppColors.green),
      onSelected: onSelected,
      itemBuilder: (context) => [
        PopupMenuItem(
          value: _RequestAction.view,
          child: Text(admission ? 'View application' : 'View request'),
        ),
        if (admission)
          const PopupMenuItem(
            value: _RequestAction.withdraw,
            child: Text('Withdraw and edit'),
          )
        else ...[
          if (item.canChangeApprover)
            const PopupMenuItem(
              value: _RequestAction.changeApprovers,
              child: Text('Change approver'),
            ),
          if (item.canWithdraw)
            const PopupMenuItem(
              value: _RequestAction.cancel,
              child: Text('Cancel request'),
            ),
        ],
      ],
    );
  }
}

class _ChangeApproverButton extends StatelessWidget {
  const _ChangeApproverButton({required this.item, required this.onPressed});

  final ApprovalItem item;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    key: item.isAdmissionReview
        ? const Key('change-admission-approvers')
        : null,
    tooltip: item.isAdmissionReview ? 'Change approvers' : 'Change approver',
    iconSize: 17,
    color: AppColors.green,
    onPressed: onPressed,
    icon: const Icon(Icons.edit_outlined),
  );
}

class _ApprovalTable extends StatelessWidget {
  const _ApprovalTable({
    required this.items,
    required this.totalItems,
    required this.firstItem,
    required this.page,
    required this.pageSize,
    required this.myApprovals,
    required this.history,
    required this.sortField,
    required this.sortAscending,
    required this.onSort,
    required this.onPrevious,
    required this.onNext,
    required this.onOpen,
    required this.onRequestAction,
  });

  final List<ApprovalItem> items;
  final int totalItems;
  final int firstItem;
  final int page;
  final int pageSize;
  final bool myApprovals;
  final bool history;
  final _ApprovalSortField sortField;
  final bool sortAscending;
  final ValueChanged<_ApprovalSortField> onSort;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final ValueChanged<ApprovalItem> onOpen;
  final void Function(ApprovalItem, _RequestAction) onRequestAction;

  ValueChanged<_RequestAction>? _actionsFor(ApprovalItem item) =>
      _hasRequestActions(item, myApprovals, history)
      ? (action) => onRequestAction(item, action)
      : null;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A17233A),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          children: [
            if (constraints.maxWidth < 1080) ...[
              _ApprovalMobileSortBar(
                sortField: sortField,
                sortAscending: sortAscending,
                onSort: onSort,
              ),
              for (final item in items)
                _ApprovalMobileCard(
                  item: item,
                  myApprovals: myApprovals,
                  history: history,
                  onTap: () => onOpen(item),
                  onRequestAction: _actionsFor(item),
                ),
            ] else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: constraints.maxWidth < 1080
                      ? 1080
                      : constraints.maxWidth,
                  child: Column(
                    children: [
                      _ApprovalTableHeader(
                        myApprovals: myApprovals,
                        history: history,
                        sortField: sortField,
                        sortAscending: sortAscending,
                        onSort: onSort,
                      ),
                      for (var i = 0; i < items.length; i++)
                        _ApprovalTableRow(
                          item: items[i],
                          myApprovals: myApprovals,
                          history: history,
                          onTap: () => onOpen(items[i]),
                          onRequestAction: _actionsFor(items[i]),
                          shaded: i.isOdd,
                        ),
                    ],
                  ),
                ),
              ),
            _ApprovalPagination(
              totalItems: totalItems,
              firstItem: firstItem,
              visibleItems: items.length,
              page: page,
              pageSize: pageSize,
              onPrevious: onPrevious,
              onNext: onNext,
            ),
          ],
        ),
      );
    },
  );
}

class _ApprovalMobileSortBar extends StatelessWidget {
  const _ApprovalMobileSortBar({
    required this.sortField,
    required this.sortAscending,
    required this.onSort,
  });

  final _ApprovalSortField sortField;
  final bool sortAscending;
  final ValueChanged<_ApprovalSortField> onSort;

  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xFFF6F9F8),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: PopupMenuButton<_ApprovalSortField>(
            tooltip: 'Choose sort field',
            onSelected: onSort,
            itemBuilder: (context) => [
              for (final field in _ApprovalSortField.values)
                PopupMenuItem(
                  value: field,
                  child: Text(_approvalSortLabel(field)),
                ),
            ],
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.sort_rounded,
                    size: 20,
                    color: AppColors.green,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sort: ${_approvalSortLabel(sortField)}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.outlined(
          tooltip: sortAscending ? 'Sort descending' : 'Sort ascending',
          onPressed: () => onSort(sortField),
          icon: Icon(
            sortAscending
                ? Icons.arrow_upward_rounded
                : Icons.arrow_downward_rounded,
          ),
        ),
      ],
    ),
  );
}

class _ApprovalMobileCard extends StatelessWidget {
  const _ApprovalMobileCard({
    required this.item,
    required this.myApprovals,
    required this.history,
    required this.onTap,
    this.onRequestAction,
  });

  final ApprovalItem item;
  final bool myApprovals;
  final bool history;
  final VoidCallback onTap;
  final ValueChanged<_RequestAction>? onRequestAction;

  @override
  Widget build(BuildContext context) => Material(
    key: ValueKey('approval-mobile-row-${item.key}'),
    color: item.pending ? const Color(0xFFFFFAEC) : Colors.white,
    child: InkWell(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        decoration: BoxDecoration(
          border: Border(
            left: item.pending
                ? const BorderSide(color: Color(0xFFF59E0B), width: 4)
                : BorderSide.none,
            bottom: const BorderSide(color: AppColors.border),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontSize: 16,
                            height: 1.35,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: _ApprovalStatusText(
                          status: item.status,
                          maxLines: 2,
                        ),
                      ),
                    ],
                  ),
                  if (item.subtitle.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      item.type == 'STAFF_LEAVE'
                          ? formatLeaveSummaryDates(item.subtitle)
                          : item.subtitle,
                      style: const TextStyle(
                        color: AppColors.text,
                        fontSize: 16,
                        height: 1.4,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _ApprovalMobileMeta(
                        icon: Icons.category_outlined,
                        label: item.category.isEmpty ? 'Other' : item.category,
                      ),
                      if (onRequestAction != null &&
                          (item.isAdmissionReview || item.canChangeApprover))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: _ApprovalMobileMeta(
                                icon: Icons.person_outline_rounded,
                                label: _approvalPerson(item, myApprovals),
                              ),
                            ),
                            _ChangeApproverButton(
                              item: item,
                              onPressed: () => onRequestAction!(
                                _RequestAction.changeApprovers,
                              ),
                            ),
                          ],
                        )
                      else
                        _ApprovalMobileMeta(
                          icon: Icons.person_outline_rounded,
                          label: _approvalPerson(item, myApprovals),
                        ),
                      _ApprovalMobileMeta(
                        icon: Icons.schedule_rounded,
                        label: _dateText(
                          _approvalItemDateOrNull(item, history: history),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            if (onRequestAction case final onAction?)
              _RequestMenu(item: item, onSelected: onAction)
            else
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.green,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _ApprovalMobileMeta extends StatelessWidget {
  const _ApprovalMobileMeta({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0xFFF3F6F5),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: AppColors.muted),
        const SizedBox(width: 5),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: RichText(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              text: TextSpan(
                text: label,
                style: DefaultTextStyle.of(context).style.copyWith(
                  color: AppColors.muted,
                  fontSize: 14,
                  height: 1.3,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

String _approvalSortLabel(_ApprovalSortField field) => switch (field) {
  _ApprovalSortField.request => 'Request',
  _ApprovalSortField.details => 'Details',
  _ApprovalSortField.category => 'Category',
  _ApprovalSortField.person => 'Person',
  _ApprovalSortField.date => 'Date',
  _ApprovalSortField.status => 'Status',
};

class _ApprovalTableHeader extends StatelessWidget {
  const _ApprovalTableHeader({
    required this.myApprovals,
    required this.history,
    required this.sortField,
    required this.sortAscending,
    required this.onSort,
  });

  final bool myApprovals;
  final bool history;
  final _ApprovalSortField sortField;
  final bool sortAscending;
  final ValueChanged<_ApprovalSortField> onSort;

  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xFFF6F9F8),
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
    child: Row(
      children: [
        Expanded(
          flex: 3,
          child: _ApprovalSortHeader(
            label: 'Request',
            field: _ApprovalSortField.request,
            activeField: sortField,
            ascending: sortAscending,
            onSort: onSort,
          ),
        ),
        Expanded(
          flex: 3,
          child: _ApprovalSortHeader(
            label: 'Details',
            field: _ApprovalSortField.details,
            activeField: sortField,
            ascending: sortAscending,
            onSort: onSort,
          ),
        ),
        Expanded(
          flex: 2,
          child: _ApprovalSortHeader(
            label: 'Category',
            field: _ApprovalSortField.category,
            activeField: sortField,
            ascending: sortAscending,
            onSort: onSort,
          ),
        ),
        Expanded(
          flex: 2,
          child: _ApprovalSortHeader(
            label: history
                ? 'Decided by'
                : myApprovals
                ? 'Requester'
                : 'Approver',
            field: _ApprovalSortField.person,
            activeField: sortField,
            ascending: sortAscending,
            onSort: onSort,
          ),
        ),
        Expanded(
          flex: 2,
          child: _ApprovalSortHeader(
            label: history ? 'Decision date' : 'Date',
            field: _ApprovalSortField.date,
            activeField: sortField,
            ascending: sortAscending,
            onSort: onSort,
          ),
        ),
        Expanded(
          flex: 2,
          child: _ApprovalSortHeader(
            label: 'Status',
            field: _ApprovalSortField.status,
            activeField: sortField,
            ascending: sortAscending,
            onSort: onSort,
          ),
        ),
        const SizedBox(width: 42),
      ],
    ),
  );
}

class _ApprovalSortHeader extends StatelessWidget {
  const _ApprovalSortHeader({
    required this.label,
    required this.field,
    required this.activeField,
    required this.ascending,
    required this.onSort,
  });

  final String label;
  final _ApprovalSortField field;
  final _ApprovalSortField activeField;
  final bool ascending;
  final ValueChanged<_ApprovalSortField> onSort;

  @override
  Widget build(BuildContext context) {
    final active = field == activeField;
    return InkWell(
      key: ValueKey('approval-sort-${field.name}'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => onSort(field),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 6),
        child: Row(
          children: [
            Flexible(
              child: Text(
                label.toUpperCase(),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? AppColors.green : AppColors.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .35,
                ),
              ),
            ),
            const SizedBox(width: 3),
            Icon(
              active
                  ? ascending
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded
                  : Icons.unfold_more_rounded,
              size: 15,
              color: active ? AppColors.green : AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _ApprovalTableRow extends StatelessWidget {
  const _ApprovalTableRow({
    required this.item,
    required this.myApprovals,
    required this.history,
    required this.onTap,
    required this.shaded,
    this.onRequestAction,
  });

  final ApprovalItem item;
  final bool myApprovals;
  final bool history;
  final VoidCallback onTap;
  final bool shaded;
  final ValueChanged<_RequestAction>? onRequestAction;

  @override
  Widget build(BuildContext context) => Material(
    key: ValueKey('approval-row-${item.key}'),
    color: item.pending
        ? const Color(0xFFFFF4D6)
        : shaded
        ? const Color(0xFFFBFCFC)
        : Colors.white,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        decoration: BoxDecoration(
          border: Border(
            left: item.pending
                ? const BorderSide(color: Color(0xFFF59E0B), width: 4)
                : BorderSide.none,
            bottom: const BorderSide(color: AppColors.border),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  item.type == 'STAFF_LEAVE'
                      ? formatLeaveSummaryDates(item.subtitle)
                      : item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  history && item.academicPeriod.isNotEmpty
                      ? '${item.category}\n${item.academicPeriod}'
                      : item.category.isEmpty
                      ? 'Other'
                      : item.category,
                  maxLines: history ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Flexible(
                      child: SelectionArea(
                        child: RichText(
                          maxLines: onRequestAction == null ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          text: TextSpan(
                            text: _approvalPerson(item, myApprovals),
                            style: DefaultTextStyle.of(context).style.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (onRequestAction != null &&
                        (item.isAdmissionReview || item.canChangeApprover))
                      _ChangeApproverButton(
                        item: item,
                        onPressed: () =>
                            onRequestAction!(_RequestAction.changeApprovers),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: SelectionArea(
                  child: RichText(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      text: _dateText(
                        _approvalItemDateOrNull(item, history: history),
                      ),
                      style: DefaultTextStyle.of(
                        context,
                      ).style.copyWith(color: AppColors.muted, fontSize: 12),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: _ApprovalStatusText(status: item.status),
              ),
            ),
            SizedBox(
              width: 42,
              child: onRequestAction != null
                  ? _RequestMenu(item: item, onSelected: onRequestAction!)
                  : IconButton(
                      tooltip: 'Open ${item.title}',
                      onPressed: onTap,
                      icon: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.green,
                      ),
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ApprovalStatusText extends StatelessWidget {
  const _ApprovalStatusText({required this.status, this.maxLines = 1});
  final int maxLines;
  final String status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'PENDING_APPROVAL' ||
      'PENDING_ACCEPTANCE' ||
      'CHANGES_REQUESTED' => const Color(0xFFB56F00),
      'APPROVED' ||
      'PUBLISHED' ||
      'REGENERATED' ||
      'ACCEPTED' => AppColors.green,
      'REJECTED' || 'CANCELLED' => AppColors.red,
      _ => AppColors.navy,
    };
    return Text(
      _statusText(status),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
    );
  }
}

class _ApprovalPagination extends StatelessWidget {
  const _ApprovalPagination({
    required this.totalItems,
    required this.firstItem,
    required this.visibleItems,
    required this.page,
    required this.pageSize,
    required this.onPrevious,
    required this.onNext,
  });

  final int totalItems;
  final int firstItem;
  final int visibleItems;
  final int page;
  final int pageSize;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final summary = Text(
        'Showing ${totalItems == 0 ? 0 : firstItem + 1}-${firstItem + visibleItems} of $totalItems · Page ${totalItems == 0 ? 0 : page + 1} of ${totalItems == 0 ? 0 : (totalItems + pageSize - 1) ~/ pageSize}',
        style: const TextStyle(color: AppColors.muted, fontSize: 12),
      );
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OutlinedButton(
            key: const ValueKey('approval-page-previous'),
            onPressed: onPrevious,
            child: const Text('Previous'),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: const ValueKey('approval-page-next'),
            onPressed: onNext,
            child: const Text('Next'),
          ),
        ],
      );
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: constraints.maxWidth < 520
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  summary,
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerRight, child: controls),
                ],
              )
            : Row(
                children: [
                  Expanded(child: summary),
                  controls,
                ],
              ),
      );
    },
  );
}

class _ApprovalPanel extends StatefulWidget {
  const _ApprovalPanel({
    required this.item,
    required this.onAction,
    this.onConfirmStockReceipt,
    this.onOpenSource,
    this.onReload,
    this.correctionRepository,
    this.schoolId,
    this.canManageCorrection = false,
    this.fromHistory = false,
  });
  final ApprovalItem item;
  final Future<void> Function(String action, String reason) onAction;
  final Future<void> Function(int receivedQuantity)? onConfirmStockReceipt;
  final VoidCallback? onOpenSource;
  final VoidCallback? onReload;
  final ApprovalApiClient? correctionRepository;
  final String? schoolId;
  final bool canManageCorrection;
  final bool fromHistory;
  @override
  State<_ApprovalPanel> createState() => _ApprovalPanelState();
}

class _ApprovalPanelState extends State<_ApprovalPanel> {
  bool _busy = false;
  bool _decisionInProgress = false;
  late ApprovalItem _item;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
  }

  bool get _canContinueCorrection =>
      _isReportCorrection(_item) &&
      widget.canManageCorrection &&
      widget.correctionRepository != null &&
      widget.schoolId?.isNotEmpty == true;

  Future<void> _reloadCorrection() async {
    final repository = widget.correctionRepository;
    final schoolId = widget.schoolId;
    if (repository == null || schoolId == null || schoolId.isEmpty) return;
    final inbox = await repository.getInbox(schoolId);
    final matches = [
      ...inbox.myApprovals,
      ...inbox.myRequests,
    ].where((candidate) => candidate.key == _item.key);
    if (matches.isNotEmpty && mounted) {
      setState(() => _item = matches.first);
    }
    widget.onReload?.call();
  }

  Future<void> _run(
    String action, {
    bool reasonRequired = false,
    String? reasonPrompt,
  }) async {
    if (_busy || _decisionInProgress) return;
    _decisionInProgress = true;
    try {
      var reason = '';
      int? receivedQuantity;
      if (action == 'APPROVE' && _item.type == 'SHOP_RECONCILIATION') {
        final sellerAcknowledgement = _item.status == 'AWAITING_SELLER_ACK';
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(
              sellerAcknowledgement
                  ? 'Acknowledge this count?'
                  : 'Confirm differences and close reconciliation?',
            ),
            content: Text(
              sellerAcknowledgement
                  ? 'Confirm that you have reviewed the stock and money counted for you. If there are differences, an independent administrator will resolve them.'
                  : 'This will update the recorded balances using the confirmed differences and permanently close this reconciliation. Continue only after checking the count. This action cannot be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Back'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(
                  sellerAcknowledgement
                      ? 'Acknowledge as correct'
                      : 'Confirm and continue',
                ),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      if (action == 'ACCEPT' && _item.type == 'SHOP_STOCK_HANDOVER') {
        final entries = _primarySection(_item)?.entries;
        final entry = entries == null || entries.isEmpty ? null : entries.first;
        final expectedQuantity = _item.stockHandoverQuantity;
        if (expectedQuantity == null ||
            expectedQuantity <= 0 ||
            widget.onConfirmStockReceipt == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Refresh the approvals list or open the stock handover in Shop to confirm receipt.',
              ),
            ),
          );
          return;
        }
        receivedQuantity = await showDialog<int>(
          context: context,
          builder: (context) => StockReceiptConfirmationDialog(
            description: entry?.title ?? _item.title,
            expectedQuantity: expectedQuantity,
            confirmKey: const ValueKey('approval-confirm-stock-received'),
          ),
        );
        if (receivedQuantity == null || !mounted) return;
      }
      if (action == 'CANCEL' && _item.type == 'SHOP_STOCK_HANDOVER') {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) =>
              _CancelStockIssueConfirmation(recipientName: _item.approverName),
        );
        if (confirmed != true || !mounted) return;
      }
      if (action == 'CANCEL' && _isFinanceRequest(_item)) {
        final result = await showDialog<({String reason, int? approverId})>(
          context: context,
          builder: (context) => _FinanceRequestDialog(title: _item.title),
        );
        if (result == null || !mounted) return;
        reason = result.reason;
      } else if (reasonRequired) {
        final value = await showDialog<String>(
          context: context,
          builder: (context) =>
              _DecisionReasonDialog(action: reasonPrompt ?? action),
        );
        if (value == null || !mounted) return;
        reason = value;
      }
      setState(() => _busy = true);
      if (receivedQuantity != null) {
        await widget.onConfirmStockReceipt!(receivedQuantity);
      } else {
        await widget.onAction(action, reason);
      }
      if (mounted) {
        if (_isReportCorrection(_item) && widget.correctionRepository != null) {
          await _reloadCorrection();
        } else {
          Navigator.pop(context, const _ApprovalPanelResult(reload: true));
        }
      }
    } on ApprovalApiException catch (error) {
      if (!mounted) return;
      if (error.isConflict) {
        Navigator.pop(
          context,
          _ApprovalPanelResult(reload: true, conflictMessage: error.message),
        );
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      _decisionInProgress = false;
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final profileTitle = switch (item.type) {
      'STUDENT_RECORD_CHANGE' => 'Student record change',
      'GUARDIAN_RECORD_CHANGE' => 'Guardian record change',
      'STAFF_RECORD_CHANGE' => 'Staff record change',
      _ => null,
    };
    final isStudentTransfer = item.type == 'STUDENT_TRANSFER';
    final isQuantityChange = item.type == 'STUDENT_ITEM_QUANTITY_ADJUSTMENT';
    final isRequisition = item.type == 'FINANCE_REQUISITION';
    final isMovement = item.type == 'SCHOOL_MOVEMENT';
    final compactDialog = isStudentTransfer || isQuantityChange;
    final compactDecision = profileTitle != null || compactDialog;
    final decisionSections = item.detailSections.where(
      (section) =>
          section.title == 'Decision history' ||
          section.title == 'Request history',
    );
    final correctionCompletion =
        _canContinueCorrection &&
        (item.status == 'APPROVED_REGENERATION_REQUIRED' ||
            item.status == 'REGENERATION_IN_PROGRESS' ||
            item.status == 'REGENERATION_FAILED' ||
            item.status == 'REGENERATED_AWAITING_PUBLICATION' ||
            item.status == 'PUBLICATION_IN_PROGRESS' ||
            item.status == 'PUBLICATION_FAILED');
    return Material(
      color: Colors.white,
      child: SafeArea(
        child: SizedBox(
          width: MediaQuery.sizeOf(context).width < 680
              ? MediaQuery.sizeOf(context).width
              : 620,
          height: compactDialog ? null : MediaQuery.sizeOf(context).height,
          child: Column(
            mainAxisSize: compactDialog ? MainAxisSize.min : MainAxisSize.max,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 14, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.type == 'STUDENT_ITEM_EXEMPTION'
                            ? 'Item exemption'
                            : isQuantityChange
                            ? 'Item quantity adjustment'
                            : profileTitle ??
                                  (isStudentTransfer
                                      ? 'Grade change request'
                                      : item.type == 'SHOP_STOCK_HANDOVER'
                                      ? 'Stock handover'
                                      : item.type == 'SHOP_RECONCILIATION'
                                      ? 'Reconciliation review'
                                      : item.type == 'FINANCE_EXPENSE_REVERSAL'
                                      ? 'Expense reversal'
                                      : isRequisition
                                      ? 'Requisition details'
                                      : isMovement
                                      ? item.title
                                      : _isReportCorrection(item)
                                      ? 'Report correction'
                                      : 'Approval details'),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                fit: compactDecision ? FlexFit.loose : FlexFit.tight,
                child: SingleChildScrollView(
                  padding: compactDecision
                      ? const EdgeInsets.fromLTRB(24, 24, 24, 12)
                      : const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (item.type == 'STUDENT_ITEM_EXEMPTION' ||
                          isQuantityChange)
                        _StudentItemChangeRequest(item: item)
                      else if (profileTitle != null) ...[
                        _ProfileChangeRequest(item: item),
                        if (item.pendingDocuments.isNotEmpty &&
                            widget.correctionRepository != null &&
                            widget.schoolId != null)
                          PendingStudentFiles(
                            api: AdmissionsApiClient(
                              accessToken:
                                  widget.correctionRepository!.accessToken,
                              onRefreshAccessToken: widget
                                  .correctionRepository!
                                  .onRefreshAccessToken,
                            ),
                            school: widget.schoolId!,
                            student: item.linkedStudentId,
                            changeId: item.entityId,
                            files: item.pendingDocuments,
                          ),
                      ] else if (isStudentTransfer)
                        _StudentTransferRequest(item: item)
                      else if (item.type == 'SHOP_STOCK_HANDOVER')
                        _StockHandoverRequest(
                          item: item,
                          onOpenSource: widget.onOpenSource,
                        )
                      else if (item.type == 'SHOP_RECONCILIATION')
                        _ShopReconciliationRequest(item: item)
                      else if (item.type == 'FINANCE_EXPENSE_REVERSAL')
                        _ExpenseReversalRequest(
                          item: item,
                          onOpenSource: widget.onOpenSource,
                        )
                      else if (isRequisition)
                        _RequisitionDetails(item: item)
                      else if (isMovement)
                        _MovementApproval(
                          item: item,
                          onOpenSource: widget.onOpenSource,
                        )
                      else if (_isReportCorrection(item))
                        _ReportCorrectionRequest(item: item)
                      else ...[
                        _RequestSummary(item: item),
                        if (item.type == 'PROFILE_PHOTO' && item.pending) ...[
                          const SizedBox(height: 16),
                          PhotoApproval(id: item.entityId),
                        ],
                        if (item.requesterNote.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          _RequesterNote(item: item),
                        ],
                        const SizedBox(height: 16),
                        _DecisionDetails(item: item),
                        if (item.accountFiles.isNotEmpty &&
                            widget.correctionRepository != null &&
                            widget.schoolId != null) ...[
                          const SizedBox(height: 12),
                          for (final file in item.accountFiles)
                            AccountFileLink(
                              file: file,
                              schoolId: widget.schoolId!,
                              api: FinanceApiClient(
                                accessToken:
                                    widget.correctionRepository!.accessToken,
                                onRefreshAccessToken: widget
                                    .correctionRepository!
                                    .onRefreshAccessToken,
                              ),
                            ),
                        ],
                        if (item.detailSections.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          _AdditionalRequestDetails(item: item),
                        ],
                        if (item.detailSections.isEmpty) ...[
                          const SizedBox(height: 16),
                          _RequestPeopleAndDates(item: item),
                          if (!widget.fromHistory ||
                              !item.isAdmissionReview) ...[
                            const SizedBox(height: 16),
                            _LegacyRequestDetails(item: item),
                          ],
                        ],
                      ],
                      if (widget.onOpenSource != null &&
                          !isMovement &&
                          item.type != 'SHOP_STOCK_HANDOVER' &&
                          item.type != 'FINANCE_EXPENSE_REVERSAL') ...[
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: widget.onOpenSource,
                          icon: const Icon(Icons.open_in_new_rounded),
                          label: Text(_sourceActionLabel(item)),
                        ),
                      ],
                      if (widget.fromHistory &&
                          !isStudentTransfer &&
                          !isMovement) ...[
                        const SizedBox(height: 16),
                        _PanelCard(
                          title: 'Decision',
                          icon: Icons.history_rounded,
                          child: Wrap(
                            spacing: 14,
                            runSpacing: 14,
                            children: [
                              if (!isRequisition)
                                _PanelField(
                                  label: 'Outcome',
                                  value: _statusText(item.status),
                                ),
                              if (item.approverName.isNotEmpty)
                                _PanelField(
                                  label:
                                      _isReportCorrection(item) &&
                                          item.status == 'REPUBLISHED'
                                      ? 'Approved and applied by'
                                      : 'Decided by',
                                  value: item.approverName,
                                ),
                              if (item.decidedAt != null)
                                _PanelField(
                                  label: 'Decided on',
                                  value: _dateText(item.decidedAt),
                                ),
                              if (_isReportCorrection(item) &&
                                  item.republishedAt != null) ...[
                                if (item.republishedBy.isNotEmpty)
                                  _PanelField(
                                    label: 'Republished by',
                                    value: item.republishedBy,
                                  ),
                                _PanelField(
                                  label: item.status == 'REPUBLISHED'
                                      ? 'Republished on'
                                      : 'Published on',
                                  value: _dateText(item.republishedAt),
                                ),
                              ],
                              if (!isRequisition &&
                                  item.requesterName.isNotEmpty)
                                _PanelField(
                                  label: 'Requested by',
                                  value: item.requesterName,
                                ),
                              if (item.academicPeriod.isNotEmpty)
                                _PanelField(
                                  label: 'Academic term',
                                  value: item.academicPeriod,
                                ),
                              if (item.reason.isNotEmpty &&
                                  item.reason != item.requesterNote)
                                _PanelField(
                                  label: 'Decision reason',
                                  value: item.reason,
                                ),
                            ],
                          ),
                        ),
                        for (final section in decisionSections) ...[
                          const SizedBox(height: 12),
                          ExpansionTile(
                            title: Text(section.title),
                            children: [
                              for (final entry in section.entries)
                                ListTile(
                                  title: Text(_statusText(entry.title)),
                                  subtitle: Text(
                                    [
                                      if (entry.subtitle.isNotEmpty)
                                        entry.subtitle,
                                      for (final field in entry.fields)
                                        if (field.value.isNotEmpty)
                                          field.label == 'Date'
                                              ? _dateText(
                                                  DateTime.tryParse(
                                                    field.value,
                                                  ),
                                                )
                                              : field.value,
                                    ].join('\n'),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              if (item.canApprove ||
                  item.canReject ||
                  item.canWithdraw ||
                  correctionCompletion)
                Container(
                  padding: compactDecision
                      ? const EdgeInsets.fromLTRB(24, 12, 24, 18)
                      : const EdgeInsets.all(18),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.border)),
                  ),
                  child: _busy
                      ? const Center(child: CircularProgressIndicator())
                      : correctionCompletion
                      ? _correctionCompletionActions(item)
                      : Row(
                          children: [
                            if (item.canWithdraw)
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _isReportCorrection(item)
                                      ? _run(
                                          'CANCEL',
                                          reasonRequired: true,
                                          reasonPrompt:
                                              'REPORT_CORRECTION_CANCEL',
                                        )
                                      : item.type == 'SHOP_STOCK_HANDOVER' ||
                                            _isFinanceRequest(item)
                                      ? _run('CANCEL')
                                      : _run('WITHDRAW', reasonRequired: true),
                                  child: Text(
                                    _isReportCorrection(item) ||
                                            _isFinanceRequest(item)
                                        ? 'Cancel request'
                                        : item.type == 'SHOP_STOCK_HANDOVER'
                                        ? 'Cancel issuance'
                                        : isStudentTransfer
                                        ? 'Withdraw request'
                                        : 'Withdraw approval request',
                                  ),
                                ),
                              ),
                            if (item.canWithdraw && item.canReject)
                              const SizedBox(width: 10),
                            if (item.canReject)
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _run(
                                    'REJECT',
                                    reasonRequired: true,
                                    reasonPrompt:
                                        item.type == 'SHOP_STOCK_HANDOVER'
                                        ? 'STOCK_PROBLEM'
                                        : item.type == 'SHOP_RECONCILIATION'
                                        ? item.status == 'AWAITING_SELLER_ACK'
                                              ? 'DISPUTE_COUNT'
                                              : 'RECOUNT'
                                        : item.type ==
                                              'FINANCE_EXPENSE_REVERSAL'
                                        ? 'EXPENSE_REVERSAL_DECLINE'
                                        : null,
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.red,
                                  ),
                                  child: Text(
                                    item.type == 'SHOP_STOCK_HANDOVER'
                                        ? 'Report problem'
                                        : item.type == 'SHOP_RECONCILIATION'
                                        ? item.status == 'AWAITING_SELLER_ACK'
                                              ? 'Report a problem'
                                              : 'Send for recount'
                                        : item.type ==
                                              'FINANCE_EXPENSE_REVERSAL'
                                        ? 'Decline'
                                        : _isReportCorrection(item)
                                        ? 'Reject correction'
                                        : isStudentTransfer
                                        ? 'Reject transfer'
                                        : 'Reject',
                                  ),
                                ),
                              ),
                            if ((item.canWithdraw || item.canReject) &&
                                item.canApprove)
                              const SizedBox(width: 10),
                            if (item.canApprove)
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: () => _run(
                                    item.type == 'SHOP_STOCK_HANDOVER'
                                        ? 'ACCEPT'
                                        : 'APPROVE',
                                    reasonRequired:
                                        (item.type == 'SHOP_RECONCILIATION' &&
                                            item.status !=
                                                'AWAITING_SELLER_ACK') ||
                                        item.type == 'FINANCE_EXPENSE_REVERSAL',
                                    reasonPrompt:
                                        item.type == 'FINANCE_EXPENSE_REVERSAL'
                                        ? 'EXPENSE_REVERSAL_APPROVAL'
                                        : 'RESOLUTION',
                                  ),
                                  icon: const Icon(Icons.check_rounded),
                                  label: Text(
                                    item.type == 'SHOP_STOCK_HANDOVER'
                                        ? 'Confirm receipt'
                                        : item.type == 'SHOP_RECONCILIATION'
                                        ? item.status == 'AWAITING_SELLER_ACK'
                                              ? 'Acknowledge as correct'
                                              : 'Resolve differences'
                                        : _isReportCorrection(item)
                                        ? 'Approve correction'
                                        : isStudentTransfer
                                        ? 'Approve transfer'
                                        : isQuantityChange
                                        ? 'Approve adjustment'
                                        : 'Approve',
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _correctionCompletionActions(ApprovalItem item) {
    if (item.status == 'REGENERATION_IN_PROGRESS' ||
        item.status == 'PUBLICATION_IN_PROGRESS') {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          const SizedBox(width: 12),
          Text(
            item.status == 'REGENERATION_IN_PROGRESS'
                ? 'Regenerating updated report…'
                : 'Publishing updated report…',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      );
    }
    if (item.status == 'APPROVED_REGENERATION_REQUIRED' ||
        item.status == 'REGENERATION_FAILED') {
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          key: ValueKey('regenerate-correction-${item.entityId}'),
          onPressed: () => _advanceCorrection(regenerate: true),
          icon: const Icon(Icons.refresh_rounded),
          label: Text(
            item.status == 'REGENERATION_FAILED'
                ? 'Retry regeneration'
                : 'Regenerate report',
          ),
        ),
      );
    }
    if (!item.reportWasPublished) {
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: _viewCorrectionReport,
          icon: const Icon(Icons.visibility_outlined),
          label: const Text('View regenerated report'),
        ),
      );
    }
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _viewCorrectionReport,
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('View report'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            key: ValueKey('publish-correction-${item.entityId}'),
            onPressed: () => _advanceCorrection(regenerate: false),
            icon: const Icon(Icons.publish_outlined),
            label: Text(
              item.status == 'PUBLICATION_FAILED'
                  ? 'Retry publication'
                  : item.reportWasPublished
                  ? 'Republish now'
                  : 'Publish now',
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _advanceCorrection({required bool regenerate}) async {
    if (_busy) return;
    final repository = widget.correctionRepository;
    final schoolId = widget.schoolId;
    if (repository == null || schoolId == null) return;
    setState(() => _busy = true);
    try {
      if (regenerate) {
        await repository.regenerateReportCorrection(
          schoolId: schoolId,
          requestId: _item.entityId,
        );
      } else {
        await repository.publishReportCorrection(
          schoolId: schoolId,
          requestId: _item.entityId,
        );
      }
      await _reloadCorrection();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              regenerate
                  ? 'Updated report generated. Review it before publication.'
                  : 'Updated report published successfully.',
            ),
          ),
        );
      }
    } on ApprovalApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _viewCorrectionReport() async {
    if (_busy) return;
    final repository = widget.correctionRepository;
    final schoolId = widget.schoolId;
    if (repository == null || schoolId == null) return;
    setState(() => _busy = true);
    try {
      prepareDocumentWindow();
      final bytes = await repository.getReportCorrectionPdf(
        schoolId: schoolId,
        item: _item,
      );
      await openDocumentBytes(
        bytes,
        'application/pdf',
        '${_item.customStudentId}_updated_report.pdf',
      );
    } on ApprovalApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on UnsupportedError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Report preview unavailable.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _CancelStockIssueConfirmation extends StatefulWidget {
  const _CancelStockIssueConfirmation({required this.recipientName});

  final String recipientName;

  @override
  State<_CancelStockIssueConfirmation> createState() =>
      _CancelStockIssueConfirmationState();
}

class _CancelStockIssueConfirmationState
    extends State<_CancelStockIssueConfirmation> {
  bool _affirmed = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Cancel stock issuance?'),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Cancelling will return the full quantity to the central store.',
          ),
          const SizedBox(height: 14),
          CheckboxListTile(
            key: const ValueKey('stock-cancellation-custody-affirmation'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _affirmed,
            onChanged: (value) => setState(() => _affirmed = value == true),
            title: Text(
              'I confirm the items are still in my custody and were not handed to ${widget.recipientName}.',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Keep issuance'),
      ),
      FilledButton(
        key: const ValueKey('confirm-stock-issuance-cancellation'),
        onPressed: _affirmed ? () => Navigator.pop(context, true) : null,
        style: FilledButton.styleFrom(backgroundColor: AppColors.red),
        child: const Text('Cancel issuance'),
      ),
    ],
  );
}

class _FinanceRequestDialog extends StatefulWidget {
  const _FinanceRequestDialog({required this.title, this.approvers});

  final String title;
  final List<FeeAdjustmentApprover>? approvers;

  @override
  State<_FinanceRequestDialog> createState() => _FinanceRequestDialogState();
}

class _FinanceRequestDialogState extends State<_FinanceRequestDialog> {
  final _formKey = GlobalKey<FormState>();
  String _reason = '';
  int? _approverId;

  @override
  Widget build(BuildContext context) {
    final approvers = widget.approvers;
    final changing = approvers != null;
    return AlertDialog(
      title: Text(changing ? 'Change approver' : 'Cancel request?'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 16),
              if (changing) ...[
                ApproverFormField<int>(
                  decoration: const InputDecoration(labelText: 'New approver'),
                  options: approvers
                      .map(
                        (person) => ApproverOption(
                          value: person.id,
                          name: person.name,
                          role: person.role,
                        ),
                      )
                      .toList(),
                  onChanged: (value) => _approverId = value,
                  validator: (value) =>
                      value == null ? 'Select an approver.' : null,
                ),
                const SizedBox(height: 12),
              ] else ...[
                const Text(
                  'The request will be marked as cancelled and kept in History.',
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                minLines: 2,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Reason'),
                onSaved: (value) => _reason = (value ?? '').trim(),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) => (value ?? '').trim().length < 5
                    ? 'Enter at least 5 characters.'
                    : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Back'),
        ),
        FilledButton(
          style: changing
              ? null
              : FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
          onPressed: () {
            final form = _formKey.currentState!;
            if (!form.validate()) return;
            form.save();
            Navigator.pop(context, (reason: _reason, approverId: _approverId));
          },
          child: Text(changing ? 'Save approver' : 'Cancel request'),
        ),
      ],
    );
  }
}

class _DecisionReasonDialog extends StatefulWidget {
  const _DecisionReasonDialog({required this.action});
  final String action;

  @override
  State<_DecisionReasonDialog> createState() => _DecisionReasonDialogState();
}

class _DecisionReasonDialogState extends State<_DecisionReasonDialog> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(switch (widget.action) {
      'REJECT' => 'Reject request',
      'STOCK_PROBLEM' => 'Report a stock problem',
      'DISPUTE_COUNT' => 'Dispute this count',
      'RECOUNT' => 'Reject and recount',
      'RESOLUTION' => 'Record the resolution',
      'EXPENSE_REVERSAL_APPROVAL' => 'Approve expense reversal',
      'EXPENSE_REVERSAL_DECLINE' => 'Decline expense reversal',
      'REPORT_CORRECTION_CANCEL' => 'Cancel correction request',
      _ => 'Withdraw approval request',
    }),
    content: Form(
      key: _formKey,
      child: TextFormField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        decoration: InputDecoration(
          labelText: 'Decision reason *',
          hintText: switch (widget.action) {
            'REJECT' => 'Explain why you are rejecting this request.',
            'STOCK_PROBLEM' =>
              'Explain what is wrong, such as the item or quantity.',
            'DISPUTE_COUNT' =>
              'Explain which stock or money count you disagree with.',
            'RECOUNT' => 'Explain why a fresh count is required.',
            'RESOLUTION' =>
              'Explain how the differences were checked and resolved.',
            'EXPENSE_REVERSAL_APPROVAL' =>
              'Explain why reversing this expense is correct.',
            'EXPENSE_REVERSAL_DECLINE' =>
              'Explain why this expense should not be reversed.',
            'REPORT_CORRECTION_CANCEL' =>
              'Explain why this correction request is being cancelled.',
            _ => 'Explain why you are withdrawing this request.',
          },
          helperText: '5–1000 characters. Saved in the audit trail.',
          helperMaxLines: 2,
          errorMaxLines: 2,
        ),
        validator: (value) {
          final length = (value ?? '').trim().length;
          return length < 5 || length > 1000
              ? 'Enter a decision reason (5–1000 characters).'
              : null;
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_formKey.currentState!.validate()) {
            Navigator.pop(context, _controller.text.trim());
          }
        },
        child: Text(switch (widget.action) {
          'STOCK_PROBLEM' => 'Report problem',
          'DISPUTE_COUNT' => 'Submit dispute',
          'RESOLUTION' => 'Resolve and close',
          'EXPENSE_REVERSAL_APPROVAL' => 'Approve reversal',
          'EXPENSE_REVERSAL_DECLINE' => 'Decline reversal',
          'REPORT_CORRECTION_CANCEL' => 'Cancel request',
          _ => 'Continue',
        }),
      ),
    ],
  );
}

class _ApprovalPanelResult {
  const _ApprovalPanelResult({
    this.reload = false,
    this.openSource = false,
    this.conflictMessage,
  });
  final bool reload;
  final bool openSource;
  final String? conflictMessage;
}

class _ShopReconciliationRequest extends StatelessWidget {
  const _ShopReconciliationRequest({required this.item});

  final ApprovalItem item;

  double _number(String? value) =>
      double.tryParse((value ?? '').replaceAll(RegExp(r'[^0-9.-]'), '')) ?? 0;

  String _difference(String? value, {bool money = false}) {
    final amount = _number(value);
    if (amount == 0) return 'Matches';
    final formatted = money
        ? 'GHS ${amount.abs().toStringAsFixed(2)}'
        : '${amount.abs().toInt()}';
    return '$formatted ${amount < 0 ? 'short' : 'extra'}';
  }

  Widget _metric(String label, String value, IconData icon, Color color) =>
      Container(
        width: 250,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.07),
          border: Border.all(color: color.withValues(alpha: 0.2)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 21),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    displayPublicIds(value),
                    style: TextStyle(color: color, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _line(ApprovalDetailEntry entry) {
    final difference = _fieldValue(entry, 'Difference');
    final explanation = _fieldValue(entry, 'Explanation');
    final money =
        entry.title == 'Cash held' || entry.title == 'Mobile Money records';
    final changed = _number(difference) != 0;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    if (entry.subtitle.isNotEmpty)
                      Text(
                        entry.subtitle,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: (changed ? AppColors.red : AppColors.green).withValues(
                    alpha: 0.08,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _difference(difference, money: money),
                  style: TextStyle(
                    color: changed ? AppColors.red : AppColors.green,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 5,
            children: [
              Text('Expected: ${_fieldValue(entry, 'Expected') ?? '—'}'),
              Text(
                'Counted: ${_fieldValue(entry, 'Counted') ?? _fieldValue(entry, 'Verified') ?? '—'}',
              ),
            ],
          ),
          if (changed) ...[
            const SizedBox(height: 6),
            Text(
              'Explanation: ${explanation == null || explanation == 'null' || explanation.trim().isEmpty ? 'Not provided' : explanation}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _primarySection(item)?.entries ?? const [];
    final cash = entries
        .where((entry) => entry.title == 'Cash held')
        .firstOrNull;
    final momo = entries
        .where((entry) => entry.title == 'Mobile Money records')
        .firstOrNull;
    final stock = entries
        .where(
          (entry) =>
              entry.title != 'Cash held' &&
              entry.title != 'Mobile Money records',
        )
        .toList();
    final stockDifferences = stock
        .where((entry) => _number(_fieldValue(entry, 'Difference')) != 0)
        .toList();
    final cashDifference = _number(
      cash == null ? null : _fieldValue(cash, 'Difference'),
    );
    final momoDifference = _number(
      momo == null ? null : _fieldValue(momo, 'Difference'),
    );
    final seller = item.title.replaceFirst(
      RegExp(r'^Independent count\s*·\s*'),
      '',
    );
    final acknowledging = item.status == 'AWAITING_SELLER_ACK';
    final attention = <ApprovalDetailEntry>[
      ...stockDifferences,
      if (cash != null && cashDifference != 0) cash,
      if (momo != null && momoDifference != 0) momo,
    ];

    return Column(
      key: const ValueKey('shop-reconciliation-approval-details'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatusPill(status: item.status),
        const SizedBox(height: 14),
        Text(
          seller,
          style: const TextStyle(
            color: AppColors.navy,
            fontSize: 22,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(item.subtitle, style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: acknowledging
                ? AppColors.green.withValues(alpha: 0.07)
                : AppColors.amber.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                acknowledging
                    ? 'Your confirmation is required'
                    : 'Your independent decision is required',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 5),
              Text(
                acknowledging
                    ? 'Review the count below. Acknowledge only if the figures are correct; report a problem if anything is wrong.'
                    : 'Review every difference and explanation. Resolve only after an independent check, or send it for a recount.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _StockHandoverField(label: 'Seller being reconciled', value: seller),
        _StockHandoverField(label: 'Counted by', value: item.requesterName),
        _StockHandoverField(
          label: acknowledging ? 'Acknowledged by' : 'Independent approver',
          value: item.approverName,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _metric(
              'Stock checked',
              '${stock.length} item lines',
              Icons.inventory_2_outlined,
              AppColors.green,
            ),
            _metric(
              'Stock differences',
              stockDifferences.isEmpty
                  ? 'None'
                  : '${stockDifferences.length} need attention',
              Icons.warning_amber_rounded,
              stockDifferences.isEmpty ? AppColors.green : AppColors.red,
            ),
            _metric(
              'Cash difference',
              _difference(
                cash == null ? null : _fieldValue(cash, 'Difference'),
                money: true,
              ),
              Icons.payments_outlined,
              cashDifference == 0 ? AppColors.green : AppColors.red,
            ),
            _metric(
              'Mobile Money difference',
              _difference(
                momo == null ? null : _fieldValue(momo, 'Difference'),
                money: true,
              ),
              Icons.phone_android_outlined,
              momoDifference == 0 ? AppColors.green : AppColors.red,
            ),
          ],
        ),
        const SizedBox(height: 18),
        _PanelCard(
          title: 'Differences requiring attention',
          icon: attention.isEmpty
              ? Icons.check_circle_outline
              : Icons.warning_amber_rounded,
          child: attention.isEmpty
              ? const Text('All stock and money records match the count.')
              : Column(children: [for (final entry in attention) _line(entry)]),
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: ExpansionTile(
            key: const ValueKey('shop-reconciliation-full-count'),
            initiallyExpanded: stock.length <= 5,
            title: const Text(
              'Review all stock count lines',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text('${stock.length} item lines'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [for (final entry in stock) _line(entry)],
          ),
        ),
      ],
    );
  }
}

class _MovementApproval extends StatelessWidget {
  const _MovementApproval({required this.item, this.onOpenSource});
  final ApprovalItem item;
  final VoidCallback? onOpenSource;

  @override
  Widget build(BuildContext context) {
    final entry = _primarySection(item)?.entries.firstOrNull;
    final route = item.subtitle.split(' → ');
    final from = entry?.fieldValue('From') ?? route.first;
    final to = entry?.fieldValue('To') ?? (route.length > 1 ? route.last : '');
    final handler = entry?.fieldValue('Handled by') ?? '';
    final recipient = entry?.fieldValue('Cash recipient') ?? '';
    final amount = item.amount == null
        ? entry?.fieldValue('Amount') ?? ''
        : 'GH₵ ${item.amount!.toStringAsFixed(2)}';
    final showAction =
        item.status == 'PENDING_DISBURSEMENT' ||
        item.status == 'AWAITING_RECIPIENT_CONFIRMATION';
    String shortAccount(String value) =>
        value.replaceFirst(RegExp(r' · ACC-\d+$'), '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                amount,
                style: const TextStyle(
                  color: AppColors.navy,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            _StatusPill(status: item.status),
          ],
        ),
        const SizedBox(height: 12),
        _StockHandoverField(label: 'From', value: shortAccount(from)),
        _StockHandoverField(label: 'To', value: shortAccount(to)),
        if (recipient.isNotEmpty)
          _StockHandoverField(label: 'Cash recipient', value: recipient),
        if (item.requesterNote.trim().isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text('Purpose', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(item.requesterNote.trim()),
        ],
        const SizedBox(height: 16),
        if (item.requesterName.isNotEmpty)
          Text(
            'Requested by ${item.requesterName}',
            style: const TextStyle(color: AppColors.muted),
          ),
        if (handler.isNotEmpty && handler != item.requesterName)
          Text(
            'Handled by $handler',
            style: const TextStyle(color: AppColors.muted),
          ),
        if (showAction && onOpenSource != null) ...[
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: onOpenSource,
            child: const Text('Open in Transactions'),
          ),
        ],
        const SizedBox(height: 8),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('More details'),
          children: [
            for (final detail in <String, String>{
              'From account': from,
              'To account': to,
              'Approver': item.approverName,
              'Requested on': _dateText(item.submittedAt ?? item.createdAt),
              if (item.decidedAt != null)
                'Decided on': _dateText(item.decidedAt),
              'Decision note': item.reason,
              'Academic term': item.academicPeriod,
              for (final field
                  in entry?.fields ?? const <ApprovalDetailField>[])
                if (!const {
                  'Amount',
                  'From',
                  'To',
                  'Handled by',
                  'Cash recipient',
                }.contains(field.label))
                  field.label: field.value,
            }.entries)
              if (detail.value.isNotEmpty)
                _StockHandoverField(label: detail.key, value: detail.value),
            if (!showAction && onOpenSource != null)
              TextButton(
                onPressed: onOpenSource,
                child: const Text('Open in Transactions'),
              ),
          ],
        ),
      ],
    );
  }
}

class _RequisitionDetails extends StatelessWidget {
  const _RequisitionDetails({required this.item});

  final ApprovalItem item;

  @override
  Widget build(BuildContext context) {
    final entry = _primarySection(item)?.entries.firstOrNull;
    final subtitle = item.subtitle.split(' · ');
    final reference = entry?.title.trim().isNotEmpty == true
        ? entry!.title
        : subtitle.first;
    final requested = entry?.fieldValue('Requested')?.trim();
    final amount = item.amount ?? double.tryParse(requested ?? '');
    final funding =
        entry?.fieldValue('Funding source')?.trim() ??
        (subtitle.length > 1 ? subtitle.last : '');
    final fundingLabel = switch (funding.toUpperCase()) {
      'SCHOOL_FUNDS' => 'School funds',
      'PETTY_CASH' => 'Petty cash',
      _ => funding,
    };
    final released = double.tryParse(
      entry?.fieldValue('Released amount') ?? '',
    );
    final disburser = entry?.fieldValue('Disburser')?.trim();
    final payee = entry?.fieldValue('Vendor')?.trim();
    final category = entry?.fieldValue('Category')?.trim();
    final purpose = item.requesterNote.trim();
    final requestDate = item.submittedAt ?? item.createdAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.green.withValues(alpha: .08),
            border: Border.all(color: AppColors.green.withValues(alpha: .22)),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _StatusPill(status: item.status),
              const SizedBox(height: 12),
              Text(
                item.title,
                style: const TextStyle(
                  color: AppColors.navy,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (reference.isNotEmpty)
                Text(reference, style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 16),
              Text(released == null ? 'Amount requested' : 'Amount released'),
              Text(
                released != null
                    ? 'GH₵ ${released.toStringAsFixed(2)}'
                    : amount == null
                    ? requested ?? 'Unavailable'
                    : 'GH₵ ${amount.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: AppColors.navy,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (fundingLabel.isNotEmpty) Text(fundingLabel),
            ],
          ),
        ),
        if (purpose.isNotEmpty &&
            purpose.toLowerCase() != item.title.trim().toLowerCase()) ...[
          const SizedBox(height: 22),
          const Text('Purpose', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(purpose),
        ],
        const SizedBox(height: 12),
        if (entry != null && entry.fields.any((field) => field.label == 'Item'))
          ExpansionTile(
            initiallyExpanded:
                item.status == 'PENDING_APPROVAL' || item.canApprove,
            tilePadding: EdgeInsets.zero,
            title: const Text('Requested items'),
            children: [
              for (final field in entry.fields.where(
                (field) => field.label == 'Item',
              ))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(field.value),
                ),
            ],
          ),
        _StockHandoverField(label: 'Requested by', value: item.requesterName),
        _StockHandoverField(
          label: 'Assigned approver',
          value:
              item.approverName.isEmpty ||
                  item.approverName == 'Selected approver'
              ? 'Unassigned'
              : item.approverName,
        ),
        if (disburser?.isNotEmpty ?? false)
          _StockHandoverField(label: 'Disburser', value: disburser!),
        if (requestDate != null)
          _StockHandoverField(
            label: 'Requested on',
            value: _dateText(requestDate),
          ),
        if (payee != null && payee.isNotEmpty && payee != 'Not specified')
          _StockHandoverField(label: 'Payee', value: payee),
        if (category != null &&
            category.isNotEmpty &&
            category != 'Not specified')
          _StockHandoverField(label: 'Category', value: category),
      ],
    );
  }
}

class _ExpenseReversalRequest extends StatelessWidget {
  const _ExpenseReversalRequest({
    required this.item,
    required this.onOpenSource,
  });

  final ApprovalItem item;
  final VoidCallback? onOpenSource;

  @override
  Widget build(BuildContext context) {
    final entry = _primarySection(item)?.entries.firstOrNull;
    String? value(String label) {
      final text = entry?.fieldValue(label)?.trim();
      return text == null ||
              text.isEmpty ||
              const {
                'Not available',
                'Not provided',
                'Not recorded',
              }.contains(text)
          ? null
          : text;
    }

    final expenseId =
        value('Expense ID') ??
        (item.subtitle.startsWith('EXP-') ? item.subtitle : null);
    final amount =
        value('Amount to reverse') ??
        (item.amount == null ? null : 'GH₵ ${item.amount!.toStringAsFixed(2)}');
    final channel = value('Payment channel');
    final channelLabel = switch (channel) {
      'SCHOOL_CASH' || 'FLOAT_CASH' || 'CASH' => 'Cash',
      'MOMO' || 'FLOAT_MOMO' || 'DIRECT_MOMO' => 'MoMo',
      'BANK_TRANSFER' => 'Bank transfer',
      'CHEQUE' => 'Cheque',
      _ => channel,
    };
    final effect = value('Financial effect')
        ?.replaceFirst('$amount will ', 'This amount will ')
        .replaceAll('CASH pocket', 'Cash pocket')
        .replaceAll('MOMO pocket', 'MoMo pocket');
    final note = item.requesterNote.trim();
    final reasonType = value('Reason type');
    final requestDate = item.submittedAt ?? item.createdAt;
    final recordedAmount = value('Recorded amount');
    final details = <(String, String?)>[
      if (recordedAmount != amount) ('Recorded amount', recordedAmount),
      ('Funding source', value('Funding source')),
      ('Payment method', channelLabel),
      ('Payee', value('Payee')),
      ('Receipt', value('Receipt')),
      ('Requested by', value('Requester') ?? item.requesterName),
      ('Assigned approver', value('Approver') ?? item.approverName),
      if (requestDate != null) ('Requested on', _dateText(requestDate)),
      if (!item.pending) ('Financial effect', effect),
    ].where((field) => field.$2?.isNotEmpty ?? false);

    return Column(
      key: const ValueKey('expense-reversal-compact-details'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StatusPill(status: item.status),
        const SizedBox(height: 12),
        Text(
          value('Description') ?? 'Expense record',
          style: const TextStyle(
            color: AppColors.navy,
            fontSize: 23,
            fontWeight: FontWeight.w900,
          ),
        ),
        if (expenseId != null)
          Text(expenseId, style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 14),
        const Text(
          'Full amount to reverse',
          style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          amount ?? 'Not available',
          style: const TextStyle(
            color: AppColors.navy,
            fontSize: 30,
            fontWeight: FontWeight.w900,
          ),
        ),
        if (reasonType != null || note.isNotEmpty) ...[
          const SizedBox(height: 14),
          if (reasonType != null)
            Text(
              reasonType,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          if (note.isNotEmpty) ...[
            if (reasonType != null) const SizedBox(height: 4),
            Text(note),
          ],
        ],
        if (item.pending && effect != null) ...[
          const SizedBox(height: 14),
          const Text(
            'If approved',
            style: TextStyle(
              color: AppColors.muted,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(effect, style: const TextStyle(color: AppColors.muted)),
        ],
        if (details.isNotEmpty || onOpenSource != null) ...[
          const SizedBox(height: 12),
          const Divider(height: 1),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: const Text('Original expense details'),
            children: [
              for (final (label, detail) in details)
                _StockHandoverField(label: label, value: detail!),
              if (onOpenSource != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey('expense-reversal-open-source'),
                    onPressed: onOpenSource,
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('Open expense record'),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StockHandoverRequest extends StatelessWidget {
  const _StockHandoverRequest({required this.item, this.onOpenSource});

  final ApprovalItem item;
  final VoidCallback? onOpenSource;

  @override
  Widget build(BuildContext context) {
    final section = _primarySection(item);
    final entry = section == null || section.entries.isEmpty
        ? null
        : section.entries.first;
    String value(String label, [String fallback = 'Not specified']) {
      final result = entry == null ? null : _fieldValue(entry, label);
      return result == null || result.trim().isEmpty ? fallback : result;
    }

    final itemName =
        (entry?.title.isNotEmpty == true
                ? entry!.title
                : item.title.replaceFirst(
                    RegExp(r'^Stock handover\s*·\s*'),
                    '',
                  ))
            .replaceAll(' · ', ', ');
    final status = switch (item.status) {
      'PENDING_ACCEPTANCE' =>
        'Pending — waiting on ${item.approverName.isEmpty ? 'recipient' : item.approverName} to confirm',
      'ACCEPTED' => 'Receipt confirmed',
      'REJECTED' => 'Problem reported',
      'CANCELLED' => 'Issuance cancelled',
      _ => _statusText(item.status),
    };
    final statusColor = switch (item.status) {
      'PENDING_ACCEPTANCE' => AppColors.amber,
      'ACCEPTED' => AppColors.green,
      'REJECTED' || 'CANCELLED' => AppColors.red,
      _ => AppColors.muted,
    };

    return Container(
      key: const ValueKey('stock-handover-compact-details'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            status,
            style: TextStyle(
              color: statusColor,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            itemName,
            style: const TextStyle(
              color: AppColors.navy,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Requested ${_dateText(item.submittedAt ?? item.createdAt).replaceFirst(' · ', ', ')}',
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 18),
          const Divider(height: 1),
          _StockHandoverField(
            label: 'Quantity',
            value: value('Quantity'),
            emphasized: true,
          ),
          _StockHandoverField(
            label: 'From',
            value: value('Issued by', item.requesterName),
          ),
          _StockHandoverField(
            label: 'To',
            value: value('Issued to', item.approverName),
          ),
          _StockHandoverField(label: 'Location', value: value('Location')),
          if (onOpenSource != null) ...[
            const SizedBox(height: 12),
            TextButton(
              key: const ValueKey('stock-handover-open-source'),
              onPressed: onOpenSource,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text('${_sourceActionLabel(item)} →'),
            ),
          ],
        ],
      ),
    );
  }
}

class _StockHandoverField extends StatelessWidget {
  const _StockHandoverField({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.border)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            displayPublicIds(value),
            textAlign: TextAlign.right,
            style: TextStyle(
              color: emphasized ? AppColors.green : AppColors.text,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );
}

class _RequestSummary extends StatelessWidget {
  const _RequestSummary({required this.item});
  final ApprovalItem item;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: _categoryColor(item.category).withValues(alpha: .07),
      border: Border.all(
        color: _categoryColor(item.category).withValues(alpha: .2),
      ),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: _categoryColor(item.category).withValues(alpha: .14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                _categoryIcon(item.category),
                color: _categoryColor(item.category),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _StatusPill(status: item.status),
                  const SizedBox(height: 10),
                  Text(
                    _requestSummaryTitle(item),
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      _InlineMeta(
                        icon: Icons.person_outline_rounded,
                        text: item.requesterName.isEmpty
                            ? 'Requester unavailable'
                            : item.requesterName,
                      ),
                      _InlineMeta(
                        icon: Icons.schedule_rounded,
                        text: _dateText(item.submittedAt ?? item.createdAt),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _InlineMeta extends StatelessWidget {
  const _InlineMeta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: AppColors.muted),
      const SizedBox(width: 5),
      Text(
        text,
        style: const TextStyle(
          color: AppColors.muted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _RequesterNote extends StatelessWidget {
  const _RequesterNote({required this.item});
  final ApprovalItem item;

  @override
  Widget build(BuildContext context) {
    final revised =
        (item.type == 'FEE_STRUCTURE' ||
            item.type == 'CLASS_REQUIREMENT' ||
            item.type == 'STUDENT_REQUIREMENT') &&
        (item.version ?? 1) > 1;
    return _PanelCard(
      title: item.type == 'SHOP_STOCK_HANDOVER'
          ? 'Issue note'
          : revised
          ? 'Reason for revision'
          : 'Requester note',
      icon: Icons.notes_rounded,
      child: Text(
        item.requesterNote,
        style: const TextStyle(
          color: AppColors.text,
          fontWeight: FontWeight.w600,
          height: 1.45,
        ),
      ),
    );
  }
}

class _DecisionDetails extends StatelessWidget {
  const _DecisionDetails({required this.item});
  final ApprovalItem item;

  @override
  Widget build(BuildContext context) {
    final section = _primarySection(item);
    if (section == null || section.entries.isEmpty) {
      return _LegacyRequestDetails(item: item);
    }
    return _PanelCard(
      title: _decisionSectionTitle(item.type),
      icon: _categoryIcon(item.category),
      child: Column(
        children: [
          for (var index = 0; index < section.entries.length; index++) ...[
            _DecisionRow(item: item, entry: section.entries[index]),
            if (index != section.entries.length - 1) const Divider(height: 25),
          ],
          if (item.type == 'FEE_STRUCTURE' && item.amount != null) ...[
            const Divider(height: 28),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Total per term',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: AppColors.navy,
                    ),
                  ),
                ),
                Text(
                  'GH₵ ${item.amount!.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: AppColors.green,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ProfileChangeRequest extends StatelessWidget {
  const _ProfileChangeRequest({required this.item});
  final ApprovalItem item;

  @override
  Widget build(BuildContext context) {
    final reason = item.requesterNote.trim();
    return Container(
      key: const Key('student-record-change-summary'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatusPill(status: item.status),
          const SizedBox(height: 12),
          Text(
            item.title.replaceFirst(
              RegExp(r'^(?:Record|Profile) change\s*·\s*'),
              '',
            ),
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 18),
          StudentRecordChangeDetails(sections: item.detailSections),
          const Text(
            'Reason',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          Text(reason.isEmpty ? 'Not provided' : reason),
          if (item.pending) ...[
            const SizedBox(height: 12),
            const Text(
              'Changes take effect only after approval.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 8),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const Key('student-record-change-more-details'),
              tilePadding: EdgeInsets.zero,
              title: const Text(
                'More details',
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
              children: [
                for (final detail in <String, String>{
                  (switch (item.type) {
                    'GUARDIAN_RECORD_CHANGE' => 'Guardian ID',
                    'STAFF_RECORD_CHANGE' => 'Staff account',
                    _ => 'Student ID',
                  }): item.subtitle,
                  'Requested by': item.requesterName,
                  'Approver': item.approverName,
                  'Submitted': _dateText(item.submittedAt ?? item.createdAt),
                  if (item.decidedAt != null)
                    'Decided': _dateText(item.decidedAt),
                  if (!item.pending &&
                      item.reason.isNotEmpty &&
                      item.reason != reason)
                    'Decision note': item.reason,
                }.entries)
                  if (detail.value.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 96,
                            child: Text(
                              detail.key,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              detail.value,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StudentTransferRequest extends StatelessWidget {
  const _StudentTransferRequest({required this.item});
  final ApprovalItem item;

  @override
  Widget build(BuildContext context) {
    final entry = _primarySection(item)?.entries.firstOrNull;
    final route = item.subtitle.split(RegExp(r'\s*→\s*'));
    String value(String label, [String fallback = '']) {
      final text = entry?.fieldValue(label)?.trim() ?? '';
      return text.isEmpty ? fallback : text;
    }

    final student = value(
      'Student',
      item.title.replaceFirst(RegExp(r'^Grade change\s*·\s*'), ''),
    );
    final studentId = item.linkedStudentId;
    final previousClass = value('From', route.length == 2 ? route.first : '');
    final destinationClass = value('To', route.length == 2 ? route.last : '');
    final reason = value(
      'Reason',
      item.requesterNote.isNotEmpty || !item.pending
          ? item.requesterNote.trim()
          : item.reason.trim(),
    );
    final effectiveDate = formatLeaveDate(value('Effective date'));
    final requestedAt = item.submittedAt ?? item.createdAt;

    Widget placement(String label, String name, {bool destination = false}) =>
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: destination ? AppColors.greenSoft : AppColors.background,
            borderRadius: BorderRadius.circular(10),
          ),
          child: RecordChangeValue(
            label: label,
            value: name.isEmpty ? 'Not recorded' : name,
            proposed: destination,
          ),
        );

    return Container(
      key: const ValueKey('student-transfer-approval-details'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatusPill(status: item.status),
          const SizedBox(height: 10),
          Text(
            student,
            style: const TextStyle(
              color: AppColors.navy,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (studentId.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(studentId, style: const TextStyle(color: AppColors.muted)),
          ],
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final from = placement(
                item.pending ? 'Current class' : 'Original class',
                previousClass,
              );
              final to = placement(
                'New class',
                destinationClass,
                destination: true,
              );
              if (constraints.maxWidth < 360) {
                return Column(
                  children: [
                    from,
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Icon(
                        Icons.arrow_downward_rounded,
                        color: AppColors.green,
                        size: 20,
                      ),
                    ),
                    to,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: from),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      color: AppColors.green,
                    ),
                  ),
                  Expanded(child: to),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 19,
                color: AppColors.green,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: RecordChangeValue(
                  label: 'Effective date',
                  value: effectiveDate,
                ),
              ),
            ],
          ),
          if (item.academicPeriod.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 29),
              child: Text(
                item.academicPeriod,
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Reason for change',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(reason.isEmpty ? 'Not provided' : reason),
          if (item.pending) ...[
            const SizedBox(height: 12),
            const Text(
              'Attendance follows the new class from the effective date. Approval recalculates term fees, and existing discounts and surcharges must be reapplied.',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
          const Divider(height: 28, color: AppColors.border),
          Wrap(
            spacing: 22,
            runSpacing: 12,
            children: [
              RecordChangeValue(
                label: 'Requested by',
                value: item.requesterName.isEmpty
                    ? 'Not recorded'
                    : item.requesterName,
              ),
              RecordChangeValue(
                label: item.pending ? 'Assigned approver' : 'Approver',
                value: item.approverName.isEmpty
                    ? 'Not assigned'
                    : item.approverName,
              ),
              if (requestedAt != null)
                RecordChangeValue(
                  label: 'Requested on',
                  value: formatLeaveDateTime(requestedAt),
                ),
              if (item.decidedAt != null)
                RecordChangeValue(
                  label: 'Decided on',
                  value: formatLeaveDateTime(item.decidedAt),
                ),
            ],
          ),
          if (!item.pending &&
              item.reason.isNotEmpty &&
              item.reason.trim() != reason) ...[
            const SizedBox(height: 12),
            RecordChangeValue(label: 'Decision reason', value: item.reason),
          ],
        ],
      ),
    );
  }
}

class _ReportCorrectionRequest extends StatelessWidget {
  const _ReportCorrectionRequest({required this.item});

  final ApprovalItem item;

  @override
  Widget build(BuildContext context) {
    final entries = _primarySection(item)?.entries;
    final entry = entries == null || entries.isEmpty ? null : entries.first;
    final isScore =
        entry?.fields.any((field) => field.label == 'Current score') == true;
    if (!isScore) {
      return _GenericReportCorrectionRequest(item: item);
    }
    String value(String label, [String fallback = 'Not available']) =>
        entry == null
        ? fallback
        : (_fieldValue(entry, label)?.trim().isNotEmpty == true
              ? _fieldValue(entry, label)!.trim()
              : fallback);
    final current = value('Current score');
    final proposed = value('Proposed score');
    final reason = item.requesterNote.trim().isNotEmpty
        ? item.requesterNote.trim()
        : value('Reason');
    return Container(
      key: const Key('score-correction-summary'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatusPill(status: item.status),
          const SizedBox(height: 14),
          _CorrectionProgress(
            status: item.status,
            reportWasPublished: item.reportWasPublished,
          ),
          const SizedBox(height: 14),
          Text(
            value('Assessment', item.title),
            style: const TextStyle(
              color: AppColors.navy,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            displayPublicIds(
              [
                if (item.studentName.isNotEmpty)
                  item.studentName
                else
                  'Student',
                value('Student ID', item.subtitle),
              ].join(' · '),
            ),
            style: const TextStyle(color: AppColors.muted),
          ),
          if (item.className.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Class: ${item.className}',
              key: const ValueKey('report-correction-class'),
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: RecordChangeValue(
                  label: item.status == 'REPUBLISHED'
                      ? 'Original score'
                      : 'Current score',
                  value: current,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.green,
                ),
              ),
              Expanded(
                child: RecordChangeValue(
                  label: item.status == 'REPUBLISHED'
                      ? 'Corrected score'
                      : 'Proposed score',
                  value: proposed,
                  proposed: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Reason for correction',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          Text(reason),
          const SizedBox(height: 18),
          Wrap(
            spacing: 24,
            runSpacing: 14,
            children: [
              _PanelField(label: 'Requested by', value: item.requesterName),
              _PanelField(label: 'Assigned approver', value: item.approverName),
              _PanelField(
                label: 'Submitted',
                value: _dateText(item.submittedAt ?? item.createdAt),
              ),
            ],
          ),
          if (item.status == 'PENDING_APPROVAL') ...[
            const SizedBox(height: 14),
            const Text(
              'The official score remains unchanged until this request is approved.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ] else if (item.status == 'APPROVED_REGENERATION_REQUIRED') ...[
            const SizedBox(height: 14),
            const Text(
              'The corrected score is approved. Regenerate the report to create an updated version.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ] else if (item.status == 'REGENERATED_AWAITING_PUBLICATION') ...[
            const SizedBox(height: 14),
            const Text(
              'The updated report is ready. Review it before publishing the new official version.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ] else if (item.status == 'REGENERATED') ...[
            const SizedBox(height: 14),
            const Text(
              'The corrected draft report has been regenerated. It can be published later from Report Cards.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ] else if (item.status == 'REPUBLISHED' ||
              item.status == 'PUBLISHED') ...[
            const SizedBox(height: 14),
            const Text(
              'The updated report has been published and is now the official version.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

class _GenericReportCorrectionRequest extends StatelessWidget {
  const _GenericReportCorrectionRequest({required this.item});

  final ApprovalItem item;

  @override
  Widget build(BuildContext context) {
    final section = _primarySection(item);
    return Container(
      key: const Key('report-source-correction-summary'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatusPill(status: item.status),
          const SizedBox(height: 14),
          _CorrectionProgress(
            status: item.status,
            reportWasPublished: item.reportWasPublished,
          ),
          const SizedBox(height: 18),
          Text(
            item.title,
            style: const TextStyle(
              color: AppColors.navy,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(item.subtitle, style: const TextStyle(color: AppColors.muted)),
          if (item.className.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Class: ${item.className}',
              key: const ValueKey('report-correction-class'),
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (section != null) ...[
            const SizedBox(height: 18),
            ...section.entries.map(
              (entry) => Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    if (entry.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        entry.subtitle,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    ...entry.fields.map(
                      (field) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 125,
                              child: Text(
                                field.label,
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                field.value,
                                style: TextStyle(
                                  fontWeight: field.emphasized
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: field.emphasized
                                      ? AppColors.green
                                      : AppColors.navy,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CorrectionProgress extends StatelessWidget {
  const _CorrectionProgress({
    required this.status,
    required this.reportWasPublished,
  });

  final String status;
  final bool reportWasPublished;

  @override
  Widget build(BuildContext context) {
    final step = switch (status) {
      'PENDING_APPROVAL' => 0,
      'APPROVED_REGENERATION_REQUIRED' => 1,
      'REGENERATION_IN_PROGRESS' || 'REGENERATION_FAILED' => 2,
      'REGENERATED' => 2,
      'REGENERATED_AWAITING_PUBLICATION' => 3,
      'PUBLICATION_IN_PROGRESS' || 'PUBLICATION_FAILED' => 4,
      'PUBLISHED' || 'REPUBLISHED' => 4,
      _ => 0,
    };
    final labels = reportWasPublished
        ? const ['Approval', 'Approved', 'Regenerate', 'Review', 'Publish']
        : const ['Approval', 'Approved', 'Regenerate'];
    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: 6,
        runSpacing: 8,
        children: List.generate(labels.length, (index) {
          final complete = index <= step;
          final active = index == step;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: active
                  ? const Color(0xFFE1F3EF)
                  : complete
                  ? const Color(0xFFF0F8F6)
                  : const Color(0xFFF4F6F8),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active ? AppColors.green : AppColors.border,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  complete ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 14,
                  color: complete ? AppColors.green : AppColors.muted,
                ),
                const SizedBox(width: 5),
                Text(
                  labels[index],
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                    color: complete ? AppColors.navy : AppColors.muted,
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _StudentItemChangeRequest extends StatelessWidget {
  const _StudentItemChangeRequest({required this.item});
  final ApprovalItem item;

  @override
  Widget build(BuildContext context) {
    final entries =
        _primarySection(item)?.entries ?? const <ApprovalDetailEntry>[];
    final entry = entries.isEmpty ? null : entries.first;
    String field(String label) =>
        entry == null ? '' : (_fieldValue(entry, label) ?? '').trim();
    final student = field('Student');
    final itemName = field('Item');
    final quantityChange = item.type == 'STUDENT_ITEM_QUANTITY_ADJUSTMENT';
    final reason = item.requesterNote.trim().isNotEmpty
        ? item.requesterNote.trim()
        : field('Reason').isNotEmpty
        ? field('Reason')
        : item.reason;
    final quantities = [
      if (field('Current requirement').isNotEmpty)
        '${field('Current requirement')} required',
      if (field('Already received').isNotEmpty)
        '${field('Already received')} received',
    ].join(' · ');
    final metadata = <String, String>{
      'Student ID': field('Student ID'),
      'Academic period': field('Academic period').isEmpty
          ? item.academicPeriod
          : field('Academic period'),
      'Requested by': item.requesterName,
      'Approver': item.approverName,
      'Created': _dateText(item.createdAt),
      'Submitted': _dateText(item.submittedAt ?? item.createdAt),
      'Last updated': _dateText(item.updatedAt),
      'Scope': field('Requested change'),
      if (item.decidedAt != null) 'Decided': _dateText(item.decidedAt),
      if (!item.pending && item.reason.isNotEmpty && item.reason != reason)
        'Decision note': item.reason,
    };
    return Container(
      key: Key(
        quantityChange
            ? 'item-quantity-adjustment-summary'
            : 'item-exemption-summary',
      ),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatusPill(status: item.status),
          const SizedBox(height: 14),
          Text(
            [
              student.isEmpty ? item.title : student,
              field('Class'),
            ].where((value) => value.isNotEmpty).join(' · '),
            style: const TextStyle(
              color: AppColors.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            itemName.isEmpty
                ? (item.subtitle.isEmpty ? 'Item not specified' : item.subtitle)
                : itemName,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
          if (quantityChange) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Current quantity',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          field('Current requirement'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    color: AppColors.green,
                    size: 19,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Proposed quantity',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          field('Proposed quantity'),
                          style: const TextStyle(
                            color: AppColors.green,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (field('Already received').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${field('Already received')} received',
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
          ] else if (quantities.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(quantities, style: const TextStyle(color: AppColors.muted)),
          ],
          const SizedBox(height: 18),
          const Text(
            'Reason',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          Text(reason.isEmpty ? 'Not provided' : reason),
          const SizedBox(height: 14),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: Key(
                quantityChange
                    ? 'item-quantity-adjustment-more-details'
                    : 'item-exemption-more-details',
              ),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 4),
              title: const Text(
                'More details',
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
              children: [
                for (final detail in metadata.entries)
                  if (detail.value.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 110,
                            child: Text(
                              detail.key,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              detail.value,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DecisionRow extends StatelessWidget {
  const _DecisionRow({required this.item, required this.entry});
  final ApprovalItem item;
  final ApprovalDetailEntry entry;

  @override
  Widget build(BuildContext context) {
    if (item.type == 'SCHOOL_ACCOUNT') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final field in entry.fields)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      field.label,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Text(
                      field.value,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }
    if (item.type == 'SHOP_INVENTORY_ADJUSTMENT') {
      return _InventoryAdjustmentDecisionRow(entry: entry);
    }
    if (item.type == 'SHOP_RECONCILIATION') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.title,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(entry.subtitle, style: const TextStyle(color: AppColors.muted)),
          for (final field in entry.fields)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${field.label}: ${field.value}'),
            ),
        ],
      );
    }
    final title = switch (item.type) {
      'FEE_ADJUSTMENT' ||
      'PAYMENT_REVERSAL' ||
      'STUDENT_TRANSFER' => _fieldValue(entry, 'Student') ?? entry.title,
      'STUDENT_REQUIREMENT' => _fieldValue(entry, 'Item') ?? entry.title,
      _ => entry.title,
    };
    final trailing = switch (item.type) {
      'CLASS_REQUIREMENT' ||
      'STUDENT_REQUIREMENT' => _fieldValue(entry, 'Quantity'),
      'FEE_ADJUSTMENT' => _fieldValue(entry, 'Amount'),
      'PAYMENT_REVERSAL' => _fieldValue(entry, 'Amount to reverse'),
      'STUDENT_TRANSFER' => _fieldValue(entry, 'Effective date'),
      'SHOP_STOCK_HANDOVER' => _fieldValue(entry, 'Quantity'),
      _ => _fieldValue(entry, 'Amount'),
    };
    final subtitleParts = switch (item.type) {
      'CLASS_REQUIREMENT' => [
        _fieldValue(entry, 'Due date'),
        _labelledField(entry, 'Estimated unit price', 'Est. price'),
        _labelledField(entry, 'Estimated total', 'Est. total'),
      ],
      'STUDENT_REQUIREMENT' => [
        _fieldValue(entry, 'Student'),
        _fieldValue(entry, 'Class'),
        _fieldValue(entry, 'Due date'),
        _labelledField(entry, 'Estimated unit price', 'Est. price'),
        _labelledField(entry, 'Estimated total', 'Est. total'),
      ],
      'FEE_ADJUSTMENT' => [
        _fieldValue(entry, 'Fee item'),
        _fieldValue(entry, 'Adjustment type'),
      ],
      'PAYMENT_REVERSAL' => [
        _fieldValue(entry, 'Payment reference'),
        _fieldValue(entry, 'Reason for reversal'),
      ],
      'STUDENT_TRANSFER' => [
        _transferRoute(entry),
        _fieldValue(entry, 'Reason'),
      ],
      'SHOP_STOCK_HANDOVER' => [
        _labelledField(entry, 'Issued by', 'From'),
        _labelledField(entry, 'Issued to', 'To'),
        _labelledField(entry, 'Location', 'Location'),
      ],
      'FEE_STRUCTURE' => const <String?>[],
      _ => [entry.subtitle],
    };
    final subtitle = subtitleParts
        .whereType<String>()
        .where((value) => value.isNotEmpty && value != trailing)
        .join(' · ');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.isEmpty ? item.title : title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null && trailing.isNotEmpty) ...[
          const SizedBox(width: 16),
          Text(
            trailing,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize:
                  item.type == 'CLASS_REQUIREMENT' ||
                      item.type == 'STUDENT_REQUIREMENT'
                  ? 19
                  : 15,
              fontWeight: FontWeight.w900,
              color: AppColors.green,
            ),
          ),
        ],
      ],
    );
  }
}

class _InventoryAdjustmentDecisionRow extends StatelessWidget {
  const _InventoryAdjustmentDecisionRow({required this.entry});
  final ApprovalDetailEntry entry;

  @override
  Widget build(BuildContext context) {
    final current =
        _fieldValue(entry, 'Current unassigned quantity') ?? 'Not recorded';
    final proposed =
        _fieldValue(entry, 'Proposed unassigned quantity') ?? 'Not recorded';
    final rawChange = (_fieldValue(entry, 'Quantity change') ?? '').trim();
    final reduction = rawChange.startsWith('-');
    final increase = rawChange.startsWith('+');
    final changedAmount = rawChange.replaceFirst(RegExp(r'^[+-]'), '').trim();
    final action = reduction
        ? 'Remove $changedAmount from available inventory'
        : increase
        ? 'Add $changedAmount to available inventory'
        : 'Correct available inventory to $proposed';
    final actionColor = reduction ? AppColors.red : AppColors.green;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: actionColor.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: actionColor.withValues(alpha: .24)),
          ),
          child: Row(
            children: [
              Icon(
                reduction
                    ? Icons.remove_circle_outline
                    : increase
                    ? Icons.add_circle_outline
                    : Icons.inventory_outlined,
                color: actionColor,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  action,
                  style: TextStyle(
                    color: actionColor,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _InventoryApprovalQuantity(
                label: 'Current stock',
                value: current,
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Icon(Icons.arrow_forward_rounded, color: AppColors.muted),
            ),
            Expanded(
              child: _InventoryApprovalQuantity(
                label: 'After approval',
                value: proposed,
                emphasized: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          'The available central-store quantity changes only if this request is approved.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
      ],
    );
  }
}

class _InventoryApprovalQuantity extends StatelessWidget {
  const _InventoryApprovalQuantity({
    required this.label,
    required this.value,
    this.emphasized = false,
  });
  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label.toUpperCase(),
        style: const TextStyle(
          color: AppColors.muted,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        displayPublicIds(value),
        style: TextStyle(
          color: emphasized ? AppColors.green : AppColors.navy,
          fontSize: 17,
          fontWeight: FontWeight.w900,
        ),
      ),
    ],
  );
}

class _AdditionalRequestDetails extends StatelessWidget {
  const _AdditionalRequestDetails({required this.item});
  final ApprovalItem item;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(16),
    ),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      leading: const Icon(Icons.info_outline_rounded, color: AppColors.green),
      title: const Text(
        'View additional details',
        style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy),
      ),
      subtitle: const Text(
        'Requester, assigned person and important dates',
        style: TextStyle(fontSize: 12, color: AppColors.muted),
      ),
      children: [_RequestPeopleAndDates(item: item)],
    ),
  );
}

ApprovalDetailSection? _primarySection(ApprovalItem item) {
  final expected = switch (item.type) {
    'FEE_STRUCTURE' => 'Fee items',
    'CLASS_REQUIREMENT' => 'Required items',
    'STUDENT_REQUIREMENT' => 'Student-specific item',
    'STUDENT_ITEM_EXEMPTION' => 'Student item exemption',
    'STUDENT_ITEM_QUANTITY_ADJUSTMENT' => 'Student item quantity adjustment',
    'FEE_ADJUSTMENT' => 'Adjustment request',
    'PAYMENT_REVERSAL' => 'Payment reversal request',
    'STUDENT_TRANSFER' => 'Transfer request',
    'SHOP_INVENTORY_ADJUSTMENT' => 'Inventory change',
    'SHOP_STOCK_HANDOVER' => 'Stock handover',
    'FINANCE_REQUISITION' => 'Requisition',
    'FINANCE_EXPENSE_REVERSAL' => 'Expense reversal request',
    _ => '',
  };
  for (final section in item.detailSections) {
    if (section.title == expected) return section;
  }
  return item.detailSections.isEmpty ? null : item.detailSections.first;
}

String? _fieldValue(ApprovalDetailEntry entry, String label) =>
    entry.fieldValue(label);

String? _labelledField(
  ApprovalDetailEntry entry,
  String fieldLabel,
  String displayLabel,
) {
  final value = _fieldValue(entry, fieldLabel);
  return value == null || value.isEmpty ? null : '$displayLabel $value';
}

String? _transferRoute(ApprovalDetailEntry entry) {
  final from = _fieldValue(entry, 'From');
  final to = _fieldValue(entry, 'To');
  if (from == null || to == null) return from ?? to;
  return '$from → $to';
}

String _decisionSectionTitle(String type) => switch (type) {
  'SCHOOL_ACCOUNT' => 'Account details',
  'SHOP_RECONCILIATION' => 'Counts and adjustments',
  'FEE_STRUCTURE' => 'Fees in this request',
  'CLASS_REQUIREMENT' => 'Items in this request',
  'STUDENT_REQUIREMENT' => 'Student-specific item in this request',
  'STUDENT_ITEM_EXEMPTION' => 'Item being exempted',
  'STUDENT_ITEM_QUANTITY_ADJUSTMENT' => 'Requested quantity adjustment',
  'FEE_ADJUSTMENT' => 'Requested fee adjustment',
  'PAYMENT_REVERSAL' => 'Requested payment reversal',
  'STUDENT_TRANSFER' => 'Requested grade change',
  'SHOP_INVENTORY_ADJUSTMENT' => 'Requested inventory change',
  'SHOP_STOCK_HANDOVER' => 'Stock awaiting confirmation',
  'SHOP_CUSTOMER_RETURN' => 'Return details',
  'SHOP_STAFF_RETURN' => 'Stock returned',
  'FINANCE_EXPENSE_REVERSAL' => 'Expense reversal request',
  _ => 'Request summary',
};

String _requestSummaryTitle(ApprovalItem item) {
  if (item.type != 'SHOP_INVENTORY_ADJUSTMENT') return item.title;
  final entries = _primarySection(item)?.entries;
  if (entries == null || entries.isEmpty) return item.title;
  final entry = entries.first;
  final change = (_fieldValue(entry, 'Quantity change') ?? '').trim();
  final type = entry.subtitle.toLowerCase();
  final action = type.contains('reduction') || change.startsWith('-')
      ? 'Remove stock'
      : type.contains('increase') || change.startsWith('+')
      ? 'Add stock'
      : 'Correct stock count';
  return '$action · ${entry.title}';
}

class _RequestPeopleAndDates extends StatelessWidget {
  const _RequestPeopleAndDates({required this.item});
  final ApprovalItem item;
  @override
  Widget build(BuildContext context) => _PanelCard(
    title: 'Request information',
    icon: Icons.assignment_ind_outlined,
    child: Wrap(
      spacing: 18,
      runSpacing: 18,
      children: [
        _PanelField(
          label: item.type == 'SHOP_STOCK_HANDOVER'
              ? 'Issued by'
              : 'Requested by',
          value: item.requesterName.isEmpty
              ? 'Not available'
              : item.requesterName,
        ),
        _PanelField(
          label: item.type == 'SHOP_STOCK_HANDOVER'
              ? 'Recipient'
              : 'Assigned approver',
          value: item.approverName.isEmpty ? 'Not assigned' : item.approverName,
        ),
        _PanelField(label: 'Created', value: _dateText(item.createdAt)),
        _PanelField(label: 'Submitted', value: _dateText(item.submittedAt)),
        _PanelField(label: 'Last updated', value: _dateText(item.updatedAt)),
      ],
    ),
  );
}

class _PanelCard extends StatelessWidget {
  const _PanelCard({
    required this.title,
    required this.icon,
    required this.child,
  });
  final String title;
  final IconData icon;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 19, color: AppColors.green),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: AppColors.navy,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        child,
      ],
    ),
  );
}

class _PanelField extends StatelessWidget {
  const _PanelField({
    required this.label,
    required this.value,
    this.emphasized = false,
  });
  final String label;
  final String value;
  final bool emphasized;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 245,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          displayPublicIds(value),
          style: TextStyle(
            fontSize: emphasized ? 16 : 13,
            fontWeight: emphasized ? FontWeight.w900 : FontWeight.w600,
            color: emphasized ? AppColors.green : AppColors.navy,
          ),
        ),
      ],
    ),
  );
}

class _LegacyRequestDetails extends StatelessWidget {
  const _LegacyRequestDetails({required this.item});
  final ApprovalItem item;
  @override
  Widget build(BuildContext context) => _PanelCard(
    title: 'Request details',
    icon: Icons.description_outlined,
    child: Wrap(
      spacing: 14,
      runSpacing: 14,
      children: [
        _PanelField(label: 'Category', value: item.category),
        if (item.amount != null)
          _PanelField(
            label: 'Amount',
            value: 'GH₵ ${item.amount!.toStringAsFixed(2)}',
            emphasized: true,
          ),
        if (item.reason.isNotEmpty)
          _PanelField(label: 'Reason', value: item.reason),
      ],
    ),
  );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});
  final String status;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'PENDING_APPROVAL' || 'PENDING_ACCEPTANCE' => const Color(0xFFD88A00),
      'CHANGES_REQUESTED' => const Color(0xFFD88A00),
      'APPROVED' ||
      'PUBLISHED' ||
      'REGENERATED' ||
      'ACCEPTED' => AppColors.green,
      'REJECTED' || 'CANCELLED' => Colors.red,
      _ => AppColors.blue,
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          _statusText(status),
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.myApprovals, this.history = false});
  final bool myApprovals;
  final bool history;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 70, horizontal: 24),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      children: [
        const Icon(Icons.task_alt_rounded, size: 44, color: AppColors.green),
        const SizedBox(height: 14),
        Text(
          history
              ? 'No decisions match this view'
              : myApprovals
              ? 'Nothing is waiting for you'
              : 'No requests match this view',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          history
              ? 'Try another term or change the filters.'
              : myApprovals
              ? 'New requests assigned to you will appear here.'
              : 'Requests you create will appear here for tracking.',
          style: const TextStyle(color: AppColors.muted),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 42, color: AppColors.muted),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}

String _statusText(String value) => switch (value) {
  'PENDING_DISBURSEMENT' => 'Awaiting recording',
  'PENDING_REVIEW' => 'Pending review',
  'PENDING_APPROVAL' => 'Pending approval',
  'AWAITING_SPEND_RECORD' => 'Awaiting spend record',
  'CHANGE_DUE' => 'Change to return',
  'CHANGE_DISPUTED' => 'Change discrepancy',
  'AWAITING_CHANGE_CONFIRMATION' => 'Awaiting change confirmation',
  'APPROVED_REGENERATION_REQUIRED' => 'Approved · regeneration required',
  'REGENERATION_IN_PROGRESS' => 'Regenerating report',
  'REGENERATION_FAILED' => 'Regeneration failed · retry required',
  'REGENERATED_AWAITING_PUBLICATION' => 'Regenerated · publication required',
  'REGENERATED' => 'Regenerated',
  'PUBLICATION_IN_PROGRESS' => 'Publishing report',
  'PUBLICATION_FAILED' => 'Publication failed · retry required',
  'REPUBLISHED' => 'Republished',
  'All' => 'All statuses',
  _ =>
    value
        .toLowerCase()
        .replaceAll('_', ' ')
        .split(' ')
        .map(
          (word) => word.isEmpty
              ? word
              : '${word[0].toUpperCase()}${word.substring(1)}',
        )
        .join(' '),
};

bool _isReportCorrection(ApprovalItem item) =>
    item.type == 'REPORT_CORRECTION' || item.type == 'REPORT_SCORE_CORRECTION';

String _sourceActionLabel(ApprovalItem item) {
  if (item.type == 'CLASS_EVALUATION') return 'Open class evaluation';
  final page = item.sourcePage.trim().toLowerCase();
  final title = item.title.trim().toLowerCase();
  return switch (page) {
    'assessments' => 'View score sheet',
    'evaluations' => 'View evaluation',
    'finalreports' when title.contains('progression') => 'View progression',
    'finalreports' => 'View report details',
    'students' => 'View student record',
    'staff' => 'View staff directory',
    'households' => 'View households',
    'fees' => 'View fee record',
    'expenses' when item.type == 'FINANCE_REQUISITION' =>
      'Open in Expenses & Petty Cash',
    'expenses' => 'View expense record',
    'transactions' => 'Open in Transactions',
    'transactionaccounts' when item.canWithdraw => 'Edit request',
    'transactionaccounts' => 'View account',
    'shop' => 'View inventory record',
    _ => 'Review original entry',
  };
}

DateTime? _approvalItemDateOrNull(ApprovalItem item, {bool history = false}) =>
    history
    ? item.decidedAt ?? item.updatedAt ?? item.submittedAt ?? item.createdAt
    : item.submittedAt ?? item.updatedAt ?? item.createdAt ?? item.decidedAt;

DateTime _approvalItemDate(ApprovalItem item) =>
    _approvalItemDateOrNull(item) ?? DateTime.fromMillisecondsSinceEpoch(0);

String _approvalPerson(ApprovalItem item, bool myApprovals) {
  final value = myApprovals ? item.requesterName : item.approverName;
  return value.trim().isEmpty ? 'Not assigned' : value;
}

String _dateText(DateTime? value) {
  if (value == null) return 'Not available';
  final local = value.toLocal();
  final hour = local.hour == 0
      ? 12
      : local.hour > 12
      ? local.hour - 12
      : local.hour;
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.day}/${local.month}/${local.year} · $hour:$minute ${local.hour >= 12 ? 'PM' : 'AM'}';
}

IconData _categoryIcon(String category) => switch (category) {
  'Items & supplies' => Icons.inventory_2_outlined,
  'Payment reversals' => Icons.undo_rounded,
  'Fee adjustments' => Icons.tune_rounded,
  _ => Icons.account_balance_wallet_outlined,
};

Color _categoryColor(String category) => switch (category) {
  'Items & supplies' => const Color(0xFF6657D9),
  'Payment reversals' => const Color(0xFFD45B53),
  'Fee adjustments' => const Color(0xFF3577D4),
  _ => AppColors.green,
};
