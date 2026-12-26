import '../../common/public_id.dart';
import 'package:flutter/material.dart';

import '../../common/active_view_refresh.dart';
import '../../common/approver_picker.dart';
import '../../theme/app_theme.dart';
import '../data/fee_api_client.dart';
import '../domain/fee_models.dart';
import 'fee_activity_table.dart';

Future<void> showFeeAdjustmentRecord(
  BuildContext context,
  FeeApiClient api,
  String schoolId,
  int adjustmentId,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (context) => _FeeAdjustmentRecord(
    api: api,
    schoolId: schoolId,
    adjustmentId: adjustmentId,
  ),
);

class _FeeAdjustmentRecord extends StatefulWidget {
  const _FeeAdjustmentRecord({
    required this.api,
    required this.schoolId,
    required this.adjustmentId,
  });

  final FeeApiClient api;
  final String schoolId;
  final int adjustmentId;

  @override
  State<_FeeAdjustmentRecord> createState() => _FeeAdjustmentRecordState();
}

class _FeeAdjustmentRecordState extends State<_FeeAdjustmentRecord> {
  late final _record = widget.api.getApprovalFeeAdjustment(
    widget.schoolId,
    widget.adjustmentId,
  );

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: FutureBuilder<FeeAdjustment>(
      future: _record,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return _AdjustmentReviewPanel(adjustment: snapshot.data!);
        }
        return Material(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: snapshot.hasError
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Could not open the fee adjustment.'),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close'),
                      ),
                    ],
                  )
                : const CircularProgressIndicator(),
          ),
        );
      },
    ),
  );
}

class FeeAdjustmentsContent extends StatefulWidget {
  const FeeAdjustmentsContent({
    super.key,
    required this.api,
    required this.customSchoolId,
    required this.termId,
    this.currentUserId = 0,
    this.onChanged,
  });

  final FeeApiClient api;
  final String customSchoolId;
  final int termId;
  final int currentUserId;
  final Future<void> Function()? onChanged;

  @override
  State<FeeAdjustmentsContent> createState() => _FeeAdjustmentsContentState();
}

class _FeeAdjustmentsContentState extends State<FeeAdjustmentsContent> {
  final _searchController = TextEditingController();
  final _tableScroll = ScrollController();
  FeeAdjustmentsPage? _page;
  Object? _error;
  bool _loading = true;
  int _pageIndex = 0;
  int _loadGeneration = 0;
  var _sort = (column: _AdjustmentColumn.date, ascending: false);
  ({_AdjustmentColumn column, bool ascending})? _requestedSort;
  static const _pageSize = 20;
  String? _statusFilter;
  _AdjustmentKind? _typeFilter;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant FeeAdjustmentsContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.customSchoolId != widget.customSchoolId ||
        oldWidget.termId != widget.termId) {
      _pageIndex = 0;
      _page = null;
      _load();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  List<FeeAdjustment> get _filtered {
    final query = _searchController.text.trim().toLowerCase();
    return (_page?.content ?? const <FeeAdjustment>[])
        .where((item) {
          final kind = _kind(item);
          final matchesSearch =
              query.isEmpty ||
              item.studentName.toLowerCase().contains(query) ||
              item.customStudentId.toLowerCase().contains(query) ||
              item.feeName.toLowerCase().contains(query) ||
              '${item.id}'.contains(query);
          return matchesSearch &&
              (_statusFilter == null ||
                  _adjustmentStatus(item.status) == _statusFilter) &&
              (_typeFilter == null || kind == _typeFilter);
        })
        .toList(growable: false);
  }

  Future<void> _load({bool background = false}) async {
    if (background && _loading) return;
    final generation = ++_loadGeneration;
    final sort = _requestedSort ?? _sort;
    if (widget.termId <= 0 || widget.customSchoolId.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'The current academic term is unavailable.';
      });
      return;
    }
    if (!background) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final page = await widget.api.getFeeAdjustmentsPage(
        customSchoolId: widget.customSchoolId,
        termId: widget.termId,
        page: _pageIndex,
        size: _pageSize,
        sortBy: sort.column.name,
        ascending: sort.ascending,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _page = page;
        _pageIndex = page.page;
        _sort = sort;
        _requestedSort = null;
        _error = null;
      });
    } catch (error) {
      if (mounted && generation == _loadGeneration && !background) {
        setState(() => _error = error);
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
      }
    }
  }

  void _sortBy(_AdjustmentColumn column, bool ascending) {
    if (_loading) return;
    _requestedSort = (column: column, ascending: ascending);
    _pageIndex = 0;
    _load();
  }

  int _count(String status) => (_page?.content ?? const <FeeAdjustment>[])
      .where((item) => _adjustmentStatus(item.status) == status)
      .length;

  Future<void> _openAdjustment(FeeAdjustment adjustment) async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close fee adjustment',
      barrierColor: Colors.black.withValues(alpha: .44),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, animation, secondaryAnimation) => Align(
        alignment: Alignment.centerRight,
        child: _AdjustmentReviewPanel(
          adjustment: adjustment,
          currentUserId: widget.currentUserId,
          onAction: (action) {
            Navigator.of(context).pop();
            _handleAction(adjustment, action);
          },
        ),
      ),
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          SlideTransition(
            position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
                .animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                ),
            child: child,
          ),
    );
  }

  Future<void> _handleAction(
    FeeAdjustment adjustment,
    _ReviewAction action,
  ) async {
    final selection =
        action == _ReviewAction.submit || action == _ReviewAction.reassign
        ? await _requestApproverAndReason(action)
        : null;
    if ((action == _ReviewAction.submit || action == _ReviewAction.reassign) &&
        selection == null) {
      return;
    }
    final reason = selection?.reason ?? await _requestReason(action);
    if (reason == null) return;
    await _mutate(
      () => widget.api.performFeeAdjustmentAction(
        customSchoolId: widget.customSchoolId,
        adjustmentId: adjustment.id,
        action: action.name.toUpperCase(),
        reason: reason,
        approverId: selection?.approverId,
      ),
      switch (action) {
        _ReviewAction.submit => 'Adjustment submitted for approval.',
        _ReviewAction.reassign => 'Approver changed.',
        _ReviewAction.approve => 'Adjustment approved.',
        _ReviewAction.reject => 'Adjustment rejected.',
        _ReviewAction.cancel => 'Adjustment cancelled.',
      },
    );
  }

  Future<String?> _requestReason(_ReviewAction action) async {
    final controller = TextEditingController();
    final noteIsOptional = action == _ReviewAction.approve;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${_actionLabel(action)}?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 500,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: noteIsOptional ? 'Approval note (optional)' : 'Reason *',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () {
              if (noteIsOptional || controller.text.trim().isNotEmpty) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: Text(_actionLabel(action)),
          ),
        ],
      ),
    );
    return result;
  }

  Future<_ApproverSelection?> _requestApproverAndReason(
    _ReviewAction action,
  ) async {
    final approvers = await widget.api.getFeeAdjustmentApprovers(
      widget.customSchoolId,
    );
    if (!mounted) return null;
    int? selectedId;
    final controller = TextEditingController();
    final result = await showDialog<_ApproverSelection>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(_actionLabel(action)),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ApproverFormField<int>(
                  value: selectedId,
                  decoration: const InputDecoration(
                    labelText: 'Assigned approver *',
                  ),
                  options: approvers
                      .where((item) => item.id != widget.currentUserId)
                      .map(
                        (item) => ApproverOption(
                          value: item.id,
                          name: item.name,
                          role: item.role,
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setDialogState(() => selectedId = value),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Reason *'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () {
                if (selectedId != null && controller.text.trim().isNotEmpty) {
                  Navigator.pop(
                    context,
                    _ApproverSelection(selectedId!, controller.text.trim()),
                  );
                }
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  Future<void> _mutate(
    Future<Object?> Function() action,
    String message,
  ) async {
    setState(() => _loading = true);
    try {
      await action();
      await _load();
      await widget.onChanged?.call();
      _notify(message);
    } catch (error) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error'), backgroundColor: AppColors.red),
        );
      }
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.green),
    );
  }

  Future<void> _changePage(int page) async {
    if (_loading || page < 0 || page >= (_page?.totalPages ?? 0)) return;
    setState(() => _pageIndex = page);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return ActiveViewRefresh(
      onRefresh: () => _load(background: true),
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final page = _page;
    final start = page == null || page.totalElements == 0
        ? 0
        : page.page * page.size + 1;
    final end = page == null
        ? 0
        : (page.page * page.size + page.content.length).clamp(
            0,
            page.totalElements,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Individual fee adjustments',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Track term discounts and surcharges and their approval status.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Refresh adjustments',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (_loading && page == null)
          const _AdjustmentLoading()
        else if (_error != null && page == null)
          _AdjustmentError(error: _error!, onRetry: _load)
        else ...[
          LayoutBuilder(
            builder: (context, constraints) {
              final cardWidth = constraints.maxWidth >= 900
                  ? (constraints.maxWidth - 36) / 4
                  : (constraints.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _AdjustmentMetric(
                    width: cardWidth,
                    label: 'Pending on this page',
                    value: _count('PENDING_APPROVAL'),
                    color: AppColors.amber,
                  ),
                  _AdjustmentMetric(
                    width: cardWidth,
                    label: 'Approved on this page',
                    value: _count('APPROVED'),
                    color: AppColors.green,
                  ),
                  _AdjustmentMetric(
                    width: cardWidth,
                    label: 'Complete on this page',
                    value: _count('COMPLETE'),
                    color: AppColors.blue,
                  ),
                  _AdjustmentMetric(
                    width: cardWidth,
                    label: 'Rejected or cancelled',
                    value: _count('REJECTED') + _count('CANCELLED'),
                    color: AppColors.red,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 400,
                    child: TextField(
                      key: const Key('adjustments-search'),
                      controller: _searchController,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded),
                        hintText: 'Search this page by student, fee, or ID',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 205,
                    child: DropdownButtonFormField<String?>(
                      value: _statusFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Status'),
                      hint: const Text('All statuses'),
                      items: _statusOptions
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(_statusLabel(value)),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _statusFilter = value),
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<_AdjustmentKind?>(
                      value: _typeFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Type'),
                      hint: const Text('All types'),
                      items: const [
                        DropdownMenuItem(
                          value: _AdjustmentKind.discount,
                          child: Text('Discount'),
                        ),
                        DropdownMenuItem(
                          value: _AdjustmentKind.surcharge,
                          child: Text('Surcharge'),
                        ),
                      ],
                      onChanged: (value) => setState(() => _typeFilter = value),
                    ),
                  ),
                  if (_searchController.text.trim().isNotEmpty ||
                      _statusFilter != null ||
                      _typeFilter != null)
                    TextButton.icon(
                      key: const Key('clear-adjustment-filters'),
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _statusFilter = null;
                          _typeFilter = null;
                        });
                      },
                      icon: const Icon(Icons.filter_alt_off_rounded),
                      label: const Text('Clear filters'),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_error != null) _AdjustmentError(error: _error!, onRetry: _load),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                if ((page?.content.isEmpty ?? true))
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 72, horizontal: 24),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 36,
                            color: AppColors.muted,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'No fee adjustments for this term',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Adjustments created from a student fee account will appear here.',
                            style: TextStyle(color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (_filtered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(
                      child: Text(
                        'No adjustments on this page match the filters.',
                      ),
                    ),
                  )
                else
                  _AdjustmentTable(
                    items: _filtered,
                    currentUserId: widget.currentUserId,
                    scrollController: _tableScroll,
                    sortColumn: _sort.column,
                    sortAscending: _sort.ascending,
                    onSort: _sortBy,
                    onOpen: _openAdjustment,
                  ),
                if (_loading)
                  const Positioned.fill(
                    child: ColoredBox(
                      color: Color(0x55FFFFFF),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
              ],
            ),
          ),
          if (page != null && page.totalElements > 0) ...[
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text(
                  'Showing $start-$end of ${page.totalElements} adjustments',
                  style: const TextStyle(color: AppColors.muted),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: page.page > 0 && !_loading
                          ? () => _changePage(page.page - 1)
                          : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                      label: const Text('Previous'),
                    ),
                    Text(
                      'Page ${page.page + 1} of ${page.totalPages}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    OutlinedButton.icon(
                      onPressed: page.page + 1 < page.totalPages && !_loading
                          ? () => _changePage(page.page + 1)
                          : null,
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.chevron_right_rounded),
                      label: const Text('Next'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

enum _AdjustmentColumn {
  student('Student', 165),
  fee('Applies to', 132),
  type('Type', 99),
  amount('Amount', 112),
  creator('Created by', 146),
  date('Date', 106),
  status('Status', 116);

  const _AdjustmentColumn(this.label, this.width);

  final String label;
  final double width;
}

class _AdjustmentTable extends StatelessWidget {
  const _AdjustmentTable({
    required this.items,
    required this.currentUserId,
    required this.scrollController,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
    required this.onOpen,
  });

  final List<FeeAdjustment> items;
  final int currentUserId;
  final ScrollController scrollController;
  final _AdjustmentColumn sortColumn;
  final bool sortAscending;
  final void Function(_AdjustmentColumn, bool) onSort;
  final ValueChanged<FeeAdjustment> onOpen;

  @override
  Widget build(BuildContext context) => FeeActivityTable(
    columns: [
      for (final column in _AdjustmentColumn.values)
        FeeTableColumn(
          column.label,
          column.width,
          numeric: column == _AdjustmentColumn.amount,
        ),
    ],
    rows: [for (final item in items) _row(item)],
    scrollController: scrollController,
    sortColumn: sortColumn.index,
    ascending: sortAscending,
    onSort: (index, ascending) =>
        onSort(_AdjustmentColumn.values[index], ascending),
  );

  DataRow _row(FeeAdjustment item) {
    final kind = _kind(item);
    final action = _availableActions(item, currentUserId);
    return DataRow(
      key: ValueKey(item.id),
      onSelectChanged: (_) => onOpen(item),
      cells: [
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FeeTableText(
                _provided(item.studentName, 'Student'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              FeeTableText(
                _provided(item.customStudentId, 'ID unavailable'),
                style: const TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ],
          ),
        ),
        DataCell(FeeTableText(_provided(item.feeName, 'Fee item unavailable'))),
        DataCell(Text(_kindLabel(kind))),
        DataCell(
          FeeTableText(
            _adjustmentMoney(item),
            style: TextStyle(
              color: kind == _AdjustmentKind.discount
                  ? AppColors.green
                  : AppColors.red,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        DataCell(FeeTableText(_createdBy(item), maxLines: 2)),
        DataCell(FeeTableText(_date(item.createdDate))),
        DataCell(_StatusPill(status: item.status)),
        DataCell(
          TextButton(
            key: Key('review-adjustment-${item.id}'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: () => onOpen(item),
            child: Text(_rowActionLabel(action)),
          ),
        ),
      ],
    );
  }
}

enum _AdjustmentKind { discount, surcharge }

enum _ReviewAction { submit, reassign, approve, reject, cancel }

class _ApproverSelection {
  const _ApproverSelection(this.approverId, this.reason);
  final int approverId;
  final String reason;
}

class _AdjustmentReviewPanel extends StatelessWidget {
  const _AdjustmentReviewPanel({
    required this.adjustment,
    this.currentUserId,
    this.onAction,
  });

  final FeeAdjustment adjustment;
  final int? currentUserId;
  final ValueChanged<_ReviewAction>? onAction;

  @override
  Widget build(BuildContext context) {
    final actions = onAction == null
        ? const <_ReviewAction>[]
        : _availableActions(adjustment, currentUserId);
    return Material(
      color: Colors.white,
      child: SafeArea(
        child: SizedBox(
          width: 500,
          height: double.infinity,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 14, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        switch (_rowActionLabel(actions)) {
                          'Review' => 'Adjustment review',
                          'Manage' => 'Manage adjustment',
                          _ => 'Adjustment details',
                        },
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close adjustment',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _provided(adjustment.studentName, 'Student'),
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          _StatusPill(status: adjustment.status),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        displayPublicIds(
                          _provided(
                            adjustment.customStudentId,
                            'Student ID unavailable',
                          ),
                        ),
                        style: const TextStyle(color: AppColors.muted),
                      ),
                      const SizedBox(height: 20),
                      _ReviewInfo(
                        label: 'Adjustment ID',
                        value: displayPublicIds(
                          adjustment.publicId.isEmpty
                              ? '${adjustment.id}'
                              : adjustment.publicId,
                        ),
                      ),
                      _ReviewInfo(
                        label: 'Applies to',
                        value: _provided(
                          adjustment.feeName,
                          'Fee item unavailable',
                        ),
                      ),
                      _ReviewInfo(
                        label: 'Type',
                        value: _kindLabel(_kind(adjustment)),
                      ),
                      _ReviewInfo(
                        label: 'Amount',
                        value: _adjustmentMoney(adjustment),
                      ),
                      _ReviewInfo(
                        label: 'Reason',
                        value: _provided(
                          adjustment.description,
                          'No description provided',
                        ),
                      ),
                      _ReviewInfo(
                        label: 'Assigned approver',
                        value: _provided(
                          adjustment.assignedApproverName,
                          'Not assigned',
                        ),
                      ),
                      _ReviewInfo(
                        label: 'Created',
                        value:
                            '${_createdBy(adjustment)} · ${_date(adjustment.createdDate)}',
                      ),
                      if (adjustment.updatedDate != null)
                        _ReviewInfo(
                          label: 'Last updated',
                          value:
                              '${_updatedBy(adjustment)} · ${_date(adjustment.updatedDate)}',
                        ),
                      if (adjustment.history.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text(
                          'Action history',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        ...adjustment.history.map(
                          (item) => Padding(
                            padding: const EdgeInsets.only(bottom: 7),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayPublicIds(
                                    '${_readableCode(item.action)} · ${_actionActor(item)}',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (item.reason.trim().isNotEmpty)
                                  Text(
                                    item.reason.trim(),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                if (_approverChange(item).isNotEmpty)
                                  Text(
                                    _approverChange(item),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.muted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.blue.withValues(alpha: .08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Approved and completed adjustments affect the student fee account. Rejected and cancelled records remain visible for audit.',
                          style: TextStyle(color: AppColors.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (actions.isNotEmpty) ...[
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: actions.map((action) {
                      final primary =
                          action == _ReviewAction.approve ||
                          action == _ReviewAction.submit;
                      return primary
                          ? FilledButton.icon(
                              key: Key('adjustment-action-${action.name}'),
                              onPressed: () => onAction?.call(action),
                              icon: const Icon(Icons.check_rounded),
                              label: Text(_actionLabel(action)),
                            )
                          : OutlinedButton(
                              key: Key('adjustment-action-${action.name}'),
                              onPressed: () => onAction?.call(action),
                              child: Text(_actionLabel(action)),
                            );
                    }).toList(),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewInfo extends StatelessWidget {
  const _ReviewInfo({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: .5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            displayPublicIds(value),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _AdjustmentMetric extends StatelessWidget {
  const _AdjustmentMetric({
    required this.width,
    required this.label,
    required this.value,
    required this.color,
  });

  final double width;
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.tune_rounded, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$value',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      label,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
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
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        _statusLabel(status),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _AdjustmentLoading extends StatelessWidget {
  const _AdjustmentLoading();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(
        5,
        (index) => Container(
          height: index == 0 ? 108 : 72,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: AppColors.border.withValues(alpha: .55),
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }
}

class _AdjustmentError extends StatelessWidget {
  const _AdjustmentError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
        child: Column(
          children: [
            const Icon(Icons.cloud_off_rounded, size: 38, color: AppColors.red),
            const SizedBox(height: 12),
            const Text(
              'Unable to load fee adjustments',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

const _statusOptions = [
  'DRAFT',
  'PENDING_APPROVAL',
  'APPROVED',
  'REJECTED',
  'COMPLETE',
  'CANCELLED',
];

_AdjustmentKind _kind(FeeAdjustment item) {
  final type = item.adjustmentType.trim().toLowerCase();
  if (type.contains('discount')) return _AdjustmentKind.discount;
  if (type.contains('surcharge')) return _AdjustmentKind.surcharge;
  return item.amount < 0 ? _AdjustmentKind.discount : _AdjustmentKind.surcharge;
}

String _kindLabel(_AdjustmentKind type) =>
    type == _AdjustmentKind.discount ? 'Discount' : 'Surcharge';

String _money(double amount) {
  final absolute = amount.abs();
  final value = absolute % 1 == 0
      ? absolute.toStringAsFixed(0)
      : absolute.toStringAsFixed(2);
  return 'GH₵ $value';
}

String _adjustmentMoney(FeeAdjustment item) =>
    _kind(item) == _AdjustmentKind.discount
    ? '(${_money(item.amount)})'
    : _money(item.amount);

String _adjustmentStatus(String status) {
  final value = status.trim().toUpperCase();
  return value == 'PENDING' ? 'PENDING_APPROVAL' : value;
}

String _statusLabel(String status) {
  final normalized = _adjustmentStatus(status);
  return switch (normalized) {
    'DRAFT' => 'Draft',
    'PENDING_APPROVAL' => 'Pending approval',
    'APPROVED' => 'Approved',
    'REJECTED' => 'Rejected',
    'COMPLETE' => 'Complete',
    'CANCELLED' => 'Cancelled',
    _ => normalized.isEmpty ? 'Not provided' : normalized.replaceAll('_', ' '),
  };
}

Color _statusColor(String status) => switch (_adjustmentStatus(status)) {
  'DRAFT' => AppColors.muted,
  'PENDING_APPROVAL' => AppColors.amber,
  'APPROVED' => AppColors.green,
  'REJECTED' => AppColors.red,
  'COMPLETE' => AppColors.blue,
  'CANCELLED' => AppColors.muted,
  _ => AppColors.muted,
};

String _date(DateTime? date) {
  if (date == null) return 'Date unavailable';
  const months = [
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
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String _createdBy(FeeAdjustment item) {
  final name = item.createdByName.trim();
  final role = item.createdByRole.trim().isNotEmpty
      ? item.createdByRole.trim()
      : _readableCode(item.createdByType);
  if (name.isNotEmpty && role.isNotEmpty) return '$name · $role';
  if (name.isNotEmpty) return name;
  if (role.isNotEmpty) return role;
  return 'Creator unavailable';
}

String _updatedBy(FeeAdjustment item) {
  final name = item.updatedByName.trim();
  final role = item.updatedByRole.trim().isNotEmpty
      ? item.updatedByRole.trim()
      : _readableCode(item.updatedByType);
  if (name.isNotEmpty && role.isNotEmpty) return '$name · $role';
  if (name.isNotEmpty) return name;
  if (role.isNotEmpty) return role;
  return 'Updater unavailable';
}

String _actionActor(FeeAdjustmentAction item) {
  final name = item.actorName.trim().isEmpty
      ? 'Former user'
      : item.actorName.trim();
  final role = item.actorRoleDisplay.trim().isNotEmpty
      ? item.actorRoleDisplay.trim()
      : _readableCode(item.actorRole);
  return role.isEmpty ? name : '$name · $role';
}

String _approverChange(FeeAdjustmentAction item) {
  final previous = item.previousApproverName.trim();
  final next = item.newApproverName.trim();
  if (previous.isEmpty && next.isEmpty) return '';
  if (previous == next && next.isNotEmpty) return 'Approver: $next';
  return 'Approver: ${previous.isEmpty ? 'Unassigned' : previous} → '
      '${next.isEmpty ? 'Unassigned' : next}';
}

String _readableCode(String value) => value
    .trim()
    .split('_')
    .where((part) => part.isNotEmpty)
    .map(
      (part) =>
          '${part.substring(0, 1).toUpperCase()}'
          '${part.substring(1).toLowerCase()}',
    )
    .join(' ');

String _provided(String value, String otherwise) =>
    value.trim().isEmpty ? otherwise : value.trim();

List<_ReviewAction> _availableActions(FeeAdjustment item, int? userId) {
  if (userId == null || userId <= 0) return const [];
  final creator = item.createdById == userId;
  return switch (item.status.trim().toUpperCase()) {
    'DRAFT' when creator => const [_ReviewAction.submit, _ReviewAction.cancel],
    'PENDING_APPROVAL' when creator => const [
      _ReviewAction.reassign,
      _ReviewAction.cancel,
    ],
    'PENDING_APPROVAL' when item.assignedApproverId == userId => const [
      _ReviewAction.approve,
      _ReviewAction.reject,
    ],
    _ => const [],
  };
}

String _rowActionLabel(List<_ReviewAction> actions) {
  if (actions.contains(_ReviewAction.approve)) return 'Review';
  return actions.isEmpty ? 'View details' : 'Manage';
}

String _actionLabel(_ReviewAction action) => switch (action) {
  _ReviewAction.submit => 'Submit for approval',
  _ReviewAction.reassign => 'Change approver',
  _ReviewAction.approve => 'Approve',
  _ReviewAction.reject => 'Reject',
  _ReviewAction.cancel => 'Cancel adjustment',
};
