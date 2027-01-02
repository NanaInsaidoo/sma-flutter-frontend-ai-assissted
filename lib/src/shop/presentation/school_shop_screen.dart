import '../../term_review/data/headmaster_term_closure_api_client.dart';
import '../../term_review/presentation/term_sign_off_action.dart';
import '../../common/public_id.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../common/active_view_refresh.dart';
import '../../common/approver_picker.dart';
import '../../common/history_date_range.dart';
import '../../common/transaction_history.dart';
import '../../expenses/presentation/shop_refund_register.dart';
import '../data/shop_api_client.dart';
import '../domain/shop_refund_status.dart';
import '../../theme/app_theme.dart';
import '../../assessments/presentation/report_pdf_download.dart';
import 'shop_accounting_csv_export.dart';
import 'shop_receipt_pdf.dart';
import 'shop_reconciliation_screen.dart';
import 'shop_review_summary.dart';
import 'stock_receipt_confirmation.dart';

enum _ShopPage {
  overview,
  storefront,
  itemTypes,
  catalog,
  consignments,
  release,
  accounts,
  remittances,
  sales,
  reports,
  returns,
  staff,
  personalRemittances,
  audit,
}

enum _InventorySection { current, quarantine, adjustments, history }

enum _SalesSection { history, performance }

enum _ReturnSection { customer, staff }

enum _ReconciliationSection { staff, personal }

enum _ShopWorkspace { manager, seller }

const _shopReportTypes = {
  'SUMMARY': 'Summary',
  'SALES_PAYMENTS': 'Sales and payment entries',
  'DAILY_SALES': 'Sales activity',
  'ITEM_PERFORMANCE': 'Item performance',
  'INVENTORY': 'Inventory position',
  'ADJUSTMENTS': 'Inventory adjustments',
  'STAFF_STOCK': 'Stock held by staff',
  'RETURNS': 'Returns and refunds',
  'RECONCILIATIONS': 'Reconciliation decisions',
  'REMITTANCES': 'Cash remittances',
  'CASH_HELD': 'Current cash responsibility',
};

const _shopPermissionCodes = [
  'SELLER',
  'STOCK_HOLDER',
  'CASHIER',
  'SHOP_MANAGER',
];

String _shopPermissionLabel(String role) => switch (role) {
  'SELLER' => 'Seller',
  'STOCK_HOLDER' => 'Release only',
  'CASHIER' => 'Cashier',
  'SHOP_MANAGER' => 'Office manager',
  _ => _status(role),
};

bool _managementFromSchoolRole(ShopJson person) =>
    person['schoolManagementAccess'] as bool? ??
    const {
      'ADMINISTRATOR',
      'ADMIN',
      'HEAD_TEACHER',
      'HEADMASTER',
      'OWNER',
      'BURSAR',
    }.contains('${person['schoolRole']}'.toUpperCase());

List<String> _shopPermissionLabels(ShopJson person) {
  final active = person['activePermissions'] as Set<String>;
  return [
    for (final role in _shopPermissionCodes)
      if (role == 'SHOP_MANAGER' && _managementFromSchoolRole(person))
        'Office manager (school role)'
      else if (active.contains(role))
        _shopPermissionLabel(role),
  ];
}

class SchoolShopScreen extends StatefulWidget {
  const SchoolShopScreen({super.key, required this.api, this.role, this.signOffClient});
  final ShopApiClient api;
  final HeadmasterTermClosureApiClient? signOffClient;
  final String? role;
  @override
  State<SchoolShopScreen> createState() => _SchoolShopScreenState();
}

class _SchoolShopScreenState extends State<SchoolShopScreen> {
  ShopJson? _context, _dashboard;
  List<ShopJson> _items = [],
      _purchases = [],
      _consignments = [],
      _inventoryAdjustments = [];
  List<ShopJson> _availableCustody = [];
  List<ShopJson> _releasedReceipts = [];
  List<ShopJson> _receipts = [],
      _sales = [],
      _performanceSales = [],
      _roles = [],
      _auditEvents = [],
      _stockMovements = [],
      _customerReturns = [],
      _staffReturns = [];
  List<ShopJson> _reconciliationRecords = [], _remittanceRecords = [];
  bool _loading = true;
  String? _error;
  bool _answeringStockIssue = false;
  bool _answeringStaffReturn = false;
  bool _shopDialogOpen = false;
  bool _refreshingPendingWork = false;
  Future<void>? _navigationRefresh;
  int? _navigationRevision;
  int _dataRevision = 0;
  int _reportRevision = 0;
  int _pageVisit = 0;
  int? _salesDays = 30;
  int? _performanceDays = 30;
  DateTimeRange? _salesDates;
  DateTimeRange? _performanceDates;
  final _saleItemSearch = TextEditingController();
  String get _saleItemQuery => _saleItemSearch.text.trim().toLowerCase();
  _SalesSection _salesSection = _SalesSection.history;
  _ReturnSection _returnSection = _ReturnSection.customer;
  _ReconciliationSection _reconciliationSection = _ReconciliationSection.staff;
  int? _sellerScopeId;
  ShopJson? _report;
  bool _reportLoading = false;
  bool _downloadingReport = false;
  bool _exportingAccounting = false;
  int? _reportDays = 30;
  late DateTime _reportFrom = DateTime.now().subtract(const Duration(days: 29));
  late DateTime _reportTo = DateTime.now();
  String _reportView = 'SUMMARY';
  _ShopPage _page = _ShopPage.overview;
  _ShopWorkspace? _workspace;
  final _pageScroll = ScrollController();
  _InventorySection _inventorySection = _InventorySection.current;
  bool _storefrontGrid = true;
  String _storefrontSearch = '';
  final _shopStaffSearch = TextEditingController();

  bool get _admin => _context?['isAdmin'] == true;
  bool get _buyer => _context?['canBuy'] == true;
  bool get _seller => _context?['canSell'] == true;
  bool get _cashier {
    final canSellAnyStock = _context?['canSellAnyStock'];
    if (canSellAnyStock is bool) return canSellAnyStock;
    return (_context?['roles'] as List? ?? []).contains('CASHIER');
  }

  bool get _personalHistory => _context?['canViewPersonalActivity'] == true;
  bool get _goods => _context?['canRelease'] == true;
  bool get _holder => _context?['canHoldStock'] == true;
  bool get _returnsOfficer =>
      _context?['canReceiveStaffReturns'] == true ||
      _context?['canIssueRefunds'] == true;
  bool get _reportViewer =>
      _context?['canViewReports'] == true || _shopManagement || _buyer;
  bool get _canManageSellers => _context?['canManageRoles'] == true;
  String get _schoolRole => widget.role?.trim().toUpperCase() ?? '';
  bool get _managementRole => const {
    'ADMIN',
    'ADMINISTRATOR',
    'HEADMASTER',
    'HEAD_TEACHER',
    'BURSAR',
  }.contains(_schoolRole);
  bool get _shopManagement =>
      _context?['canManageShop'] as bool? ??
      (_admin || _managementRole || _canManageSellers);
  bool get _hasPaymentHistory => _context?['hasPaymentHistory'] == true;
  bool get _canViewMyAccount =>
      _cashier ||
      _seller ||
      _holder ||
      _hasPaymentHistory ||
      _context?['canRequestReconciliation'] == true ||
      _reconciliationRecords.any((row) => row['staffId'] == _currentUserId);
  _ReconciliationSection get _activeReconciliationSection => !_shopManagement
      ? _ReconciliationSection.personal
      : !_canViewMyAccount
      ? _ReconciliationSection.staff
      : _reconciliationSection;
  bool get _hasReleaseHistory => _context?['hasReleaseHistory'] == true;
  bool get _releaseOnly =>
      _context?['canReceiveStock'] == true && !_seller && !_hasPaymentHistory;
  bool get _canOpenManager =>
      _shopManagement || _buyer || _returnsOfficer || _cashier;
  bool get _canOpenSeller =>
      _shopManagement ||
      _seller ||
      _holder ||
      _goods ||
      _hasReleaseHistory ||
      ((_personalHistory || _hasPaymentHistory) && !_cashier);
  bool get _canSwitchWorkspace => _canOpenManager && _canOpenSeller;
  _ShopWorkspace? get _onlyWorkspace {
    if (_canOpenManager == _canOpenSeller) return null;
    return _canOpenManager ? _ShopWorkspace.manager : _ShopWorkspace.seller;
  }

  bool get _canAssignManagers => _context?['canAssignManagers'] == true;
  bool get _managerWorkspace => _workspace == _ShopWorkspace.manager;
  bool get _sellerWorkspace => _workspace == _ShopWorkspace.seller;
  int? get _currentUserId => (_context?['currentUserId'] as num?)?.toInt();
  bool get _officePersonal =>
      _managerWorkspace && !_shopManagement && !_buyer && !_returnsOfficer;
  bool get _personalWorkspace => _sellerWorkspace || _officePersonal;
  int? get _activityScopeId =>
      _personalWorkspace ? _currentUserId : _sellerScopeId;
  bool get _reconciliationLocked =>
      _context?['reconciliationInProgress'] == true;
  bool get _canCollectPayment => _sellerWorkspace ? _seller : _cashier;
  bool _stockHolderLocked(dynamic staffId) =>
      (staffId == _currentUserId && _reconciliationLocked) ||
      _reconciliationRecords.any(
        (row) =>
            row['staffId'] == staffId &&
            activeShopReconciliationStatuses.contains(row['status']),
      );
  List<ShopJson> get _collectionChoices => _managerWorkspace && _cashier
      ? _availableCustody
            .where(
              (stock) =>
                  !_stockHolderLocked(stock['holderId'] ?? stock['sellerId']),
            )
            .toList()
      : _seller
      ? _availableCustody
            .where(
              (stock) =>
                  (stock['holderId'] ?? stock['sellerId']) == _currentUserId,
            )
            .toList()
      : [];
  bool get _sensitiveFinancials =>
      _admin ||
      const {'ADMIN', 'ADMINISTRATOR', 'HEADMASTER'}.contains(_schoolRole);
  bool get _customerOnly => !_canOpenManager && !_canOpenSeller;

  List<ShopJson> get _shopStaffRows {
    final staff = _maps(_context?['staff']);
    final staffById = {for (final person in staff) person['id']: person};
    final assignments = <dynamic, List<ShopJson>>{};
    for (final role in _roles) {
      if (_shopPermissionCodes.contains(role['roleCode'])) {
        assignments.putIfAbsent(role['userId'], () => []).add(role);
      }
    }
    final ids = {
      ...assignments.keys,
      for (final person in staff)
        if (_managementFromSchoolRole(person)) person['id'],
    };
    final rows = <ShopJson>[];
    for (final id in ids) {
      final person = staffById[id];
      final roles = assignments[id] ?? [];
      final permissions = <String>{
        for (final role in roles)
          if (role['active'] != false) '${role['roleCode']}',
      };
      final builtIn = person != null && _managementFromSchoolRole(person);
      rows.add({
        ...?person,
        'id': id,
        'userId': id,
        'name':
            person?['name'] ??
            (roles.isEmpty ? null : roles.first['userName']) ??
            'Staff',
        'activePermissions': permissions,
        'schoolManagementAccess': builtIn,
        'activeStaff': person != null,
        'active': person != null && (permissions.isNotEmpty || builtIn),
      });
    }
    rows.sort(
      (left, right) => '${left['name']}'.toLowerCase().compareTo(
        '${right['name']}'.toLowerCase(),
      ),
    );
    return rows;
  }

  ShopJson? get _scopedSeller => _shopStaffRows.cast<ShopJson?>().firstWhere(
    (seller) => seller?['userId'] == _sellerScopeId,
    orElse: () => null,
  );

  bool get _sellerScopedPage => {
    _ShopPage.consignments,
    _ShopPage.remittances,
    _ShopPage.sales,
    _ShopPage.returns,
    _ShopPage.audit,
  }.contains(_page);

  List<ShopJson> get _scopedConsignments =>
      _personalWorkspace && _currentUserId == null
      ? []
      : _activityScopeId == null
      ? _consignments
      : _consignments
            .where(
              (row) => (row['holderId'] ?? row['sellerId']) == _activityScopeId,
            )
            .toList();

  List<ShopJson> get _scopedSales => _scopeSales(_sales);

  List<ShopJson> _scopeSales(List<ShopJson> sales) =>
      _personalWorkspace && _currentUserId == null
      ? []
      : _activityScopeId == null
      ? sales
      : sales.where((row) => row['processedBy'] == _activityScopeId).toList();

  List<ShopJson> get _scopedCustomerReturns {
    if (_personalWorkspace && _currentUserId == null) return [];
    if (_activityScopeId == null) return _customerReturns;
    final saleIds = _scopedSales
        .map((sale) => sale['id'])
        .whereType<num>()
        .toSet();
    if (_personalWorkspace) {
      saleIds.addAll(
        _receipts
            .where(_issuedByMe)
            .map((r) => r['sale']?['id'])
            .whereType<num>(),
      );
    }
    return _customerReturns
        .where(
          (row) =>
              saleIds.contains(row['saleId']) ||
              row['requestedBy'] == _activityScopeId ||
              row['replacementHolderId'] == _activityScopeId,
        )
        .toList();
  }

  List<ShopJson> get _scopedStaffReturns =>
      _personalWorkspace && _currentUserId == null
      ? []
      : _activityScopeId == null
      ? _staffReturns
      : _staffReturns
            .where((row) => row['holderId'] == _activityScopeId)
            .toList();

  bool _issuedByMe(ShopJson receipt) =>
      _currentUserId != null &&
      (receipt['cashierId'] ?? receipt['sale']?['processedBy']) ==
          _currentUserId;

  bool _canReleaseReceipt(ShopJson receipt) {
    if (receipt['splitCollection'] == true) {
      return _currentUserId != null &&
          _maps(receipt['sale']?['lines']).any(
            (line) =>
                line['holderId'] == _currentUserId &&
                (line['releasedAt'] == null || _alreadyCollected(receipt)),
          );
    }
    return (_currentUserId != null &&
            receipt['custodianId'] == _currentUserId) ||
        (receipt['custodianId'] == null &&
            (_context?['roles'] as List? ?? []).contains('GOODS_STAFF'));
  }

  List<ShopJson> get _activeItems =>
      _items.where((item) => item['active'] != false).toList();

  bool _hasStockHistory(ShopJson item) {
    if (_inventoryTotalStock(item) > 0 || item['hasStockHistory'] == true) {
      return true;
    }
    if (item['hasStockHistory'] == false) return false;

    // Preserve previously stocked catalogue entries when reading older responses.
    final id = item['id'];
    return _purchases.any(
          (purchase) => _maps(purchase['lines']).any(
            (line) =>
                line['itemId'] == id && (line['quantity'] as num? ?? 0) > 0,
          ),
        ) ||
        _consignments.any((row) => row['itemId'] == id) ||
        _inventoryAdjustments.any(
          (row) =>
              row['itemId'] == id &&
              row['status'] == 'APPROVED' &&
              ((row['currentQuantity'] as num? ?? 0) > 0 ||
                  (row['proposedQuantity'] as num? ?? 0) > 0),
        ) ||
        _sales.any(
          (sale) => _maps(sale['lines']).any((line) => line['itemId'] == id),
        );
  }

  List<ShopJson> get _inventoryItems =>
      _activeItems.where(_hasStockHistory).toList();

  int _inventoryInspectionStock(ShopJson item) =>
      (item['quarantinedQuantity'] as num? ?? 0).toInt();

  List<ShopJson> get _quarantinedItems =>
      _items.where((item) => _inventoryInspectionStock(item) > 0).toList();

  List<ShopJson> get _quarantineCandidates =>
      _activeItems.where(_canIssueInventoryItem).toList();

  Future<void> _moveToQuarantine([ShopJson? item]) => _dialog(
    _QuarantineTransferDialog(
      api: widget.api,
      items: item == null ? _quarantineCandidates : [item],
      initialItem: item,
    ),
  );

  Future<void> _restoreQuarantinedStock(ShopJson item) => _dialog(
    _QuarantineTransferDialog(
      api: widget.api,
      items: [item],
      initialItem: item,
      restore: true,
    ),
  );

  List<ShopJson> get _storefrontItems {
    final query = _storefrontSearch.trim().toLowerCase();
    if (query.isEmpty) return _inventoryItems;
    return _inventoryItems.where((item) {
      final searchable = [
        item['displayName'],
        item['name'],
        item['code'],
        item['itemCode'],
        item['category'],
        item['categoryName'],
      ].whereType<Object>().join(' ').toLowerCase();
      return searchable.contains(query);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pageScroll.dispose();
    _shopStaffSearch.dispose();
    _saleItemSearch.dispose();
    super.dispose();
  }

  Future<List<ShopJson>?> _readPendingRecords(
    Future<List<ShopJson>> Function() read,
  ) async {
    try {
      return await read();
    } catch (_) {
      return null;
    }
  }

  void _applyReconciliationRecords(List<ShopJson> records) {
    if (!mounted) return;
    ShopJson? counting;
    for (final row in records) {
      if (row['staffId'] == _currentUserId &&
          activeShopReconciliationStatuses.contains(row['status'])) {
        counting = row;
        break;
      }
    }
    setState(() {
      _reconciliationRecords = records;
      if (_context != null) {
        _context = {
          ..._context!,
          'reconciliationInProgress': counting != null,
          'reconciliationStatus': counting?['status'],
          'reconciliationCounterName': counting?['counterName'],
        };
      }
    });
  }

  Future<void> _refreshPendingWork() async {
    if (_loading || _workspace == null || _refreshingPendingWork) return;
    _refreshingPendingWork = true;
    final revision = _dataRevision;
    final refreshSales = _page == _ShopPage.sales;
    final refreshReleased = _page == _ShopPage.release;
    final salesPeriod = _salesPeriod;
    final performancePeriod = _performancePeriod;
    final isCounting = _page == _ShopPage.accounts;
    final isRemitting = {
      _ShopPage.remittances,
      _ShopPage.personalRemittances,
    }.contains(_page);
    try {
      final records = await Future.wait([
        if (!isCounting)
          _readPendingRecords(widget.api.periods)
        else
          Future<List<ShopJson>?>.value(),
        if (!isRemitting)
          _readPendingRecords(widget.api.cashHandovers)
        else
          Future<List<ShopJson>?>.value(),
        _readPendingRecords(widget.api.customerReturns),
        _readPendingRecords(widget.api.staffReturns),
        if (refreshSales)
          _readPendingRecords(
            () => _salesFor(salesPeriod),
          )
        else
          Future<List<ShopJson>?>.value(),
        if (refreshSales)
          _readPendingRecords(widget.api.receipts)
        else
          Future<List<ShopJson>?>.value(),
        if (refreshReleased)
          _readPendingRecords(widget.api.releasedReceipts)
        else
          Future<List<ShopJson>?>.value(),
        if (refreshSales && performancePeriod != salesPeriod)
          _readPendingRecords(
            () => _salesFor(performancePeriod),
          )
        else
          Future<List<ShopJson>?>.value(),
      ]);
      ShopJson? refreshedDashboard;
      if (refreshSales && records[4] != null) {
        final currentById = {for (final row in _sales) row['id']: row};
        final paymentChanged = records[4]!.any((row) {
          final old = currentById[row['id']];
          return old != null &&
              (old['status'] != row['status'] ||
                  old['refundedAmount'] != row['refundedAmount']);
        });
        if (paymentChanged) {
          try {
            refreshedDashboard = await widget.api.dashboard();
          } catch (_) {}
        }
      }
      if (!mounted ||
          _loading ||
          revision != _dataRevision ||
          _workspace == null) {
        return;
      }
      final periods = records[0];
      if (periods != null) _applyReconciliationRecords(periods);
      setState(() {
        _remittanceRecords = records[1] ?? _remittanceRecords;
        _customerReturns = records[2] ?? _customerReturns;
        _staffReturns = records[3] ?? _staffReturns;
        if (refreshSales &&
            _page == _ShopPage.sales &&
            _salesPeriod == salesPeriod) {
          _sales = records[4] ?? _sales;
          _receipts = records[5] ?? _receipts;
          _dashboard = refreshedDashboard ?? _dashboard;
        }
        if (refreshSales &&
            _page == _ShopPage.sales &&
            _performancePeriod == performancePeriod) {
          _performanceSales =
              (performancePeriod == salesPeriod ? records[4] : records[7]) ??
              _performanceSales;
        }
        if (refreshReleased && _page == _ShopPage.release) {
          _releasedReceipts = records[6] ?? _releasedReceipts;
        }
      });
    } finally {
      _refreshingPendingWork = false;
    }
  }

  Future<void> _load() async {
    final revision = ++_dataRevision;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final context = await widget.api.context();
      if (!mounted || revision != _dataRevision) return;
      final management =
          context['canManageShop'] as bool? ??
          (context['isAdmin'] == true ||
              _managementRole ||
              context['canManageRoles'] == true);
      final operational =
          management ||
          context['canSell'] == true ||
          context['canTakePayment'] == true ||
          context['canViewPersonalActivity'] == true ||
          context['canRelease'] == true ||
          context['canHoldStock'] == true ||
          context['canBuy'] == true ||
          context['canReceiveStaffReturns'] == true ||
          context['canIssueRefunds'] == true;
      final empty = Future<List<ShopJson>>.value(const []);
      final salesPeriod = _salesPeriod;
      final performancePeriod = _performancePeriod;
      final (dashboard, records, accountRecords) = await (
        operational
            ? widget.api.dashboard()
            : Future.value(<String, dynamic>{}),
        Future.wait([
          widget.api.items(includeInactive: context['canBuy'] == true),
          context['canBuy'] == true ? widget.api.purchases() : empty,
          context['canAdjustInventory'] == true
              ? widget.api.inventoryAdjustments()
              : empty,
          context['canBuy'] == true ? widget.api.stockMovements() : empty,
          context['canConsign'] == true ||
                  context['canSell'] == true ||
                  context['canHoldStock'] == true
              ? widget.api.consignments(mine: context['canConsign'] != true)
              : empty,
          context['canSell'] == true ||
                  context['canSellAnyStock'] == true ||
                  (context['roles'] as List? ?? []).contains('CASHIER')
              ? widget.api.availableCustody()
              : empty,
          management ||
                  context['isAdmin'] == true ||
                  context['canSell'] == true ||
                  context['canTakePayment'] == true ||
                  context['canViewPersonalActivity'] == true ||
                  context['canRelease'] == true ||
                  context['canHoldStock'] == true
              ? widget.api.receipts()
              : empty,
          context['canRelease'] == true ||
                  context['canHoldStock'] == true ||
                  context['canSell'] == true ||
                  context['hasReleaseHistory'] == true
              ? widget.api.releasedReceipts()
              : empty,
          operational ? _salesFor(salesPeriod) : empty,
          operational && performancePeriod != salesPeriod
              ? _salesFor(performancePeriod)
              : empty,
          operational ? widget.api.customerReturns() : empty,
          operational ? widget.api.staffReturns() : empty,
          context['canManageRoles'] == true ? widget.api.roles() : empty,
          management ? widget.api.audit() : empty,
        ]),
        operational
            ? Future.wait([
                _readPendingRecords(widget.api.periods),
                _readPendingRecords(widget.api.cashHandovers),
              ])
            : Future.value(<List<ShopJson>?>[[], []]),
      ).wait;
      if (!mounted || revision != _dataRevision) return;
      final [
        items,
        purchases,
        inventoryAdjustments,
        stockMovements,
        consignments,
        availableCustody,
        receipts,
        releasedReceipts,
        sales,
        separatePerformanceSales,
        customerReturns,
        staffReturns,
        roles,
        audit,
      ] = records;
      final performanceSales = performancePeriod == salesPeriod
          ? sales
          : separatePerformanceSales;
      setState(() {
        _context = context;
        _dashboard = dashboard;
        _items = items;
        _purchases = purchases;
        _inventoryAdjustments = inventoryAdjustments;
        _stockMovements = stockMovements;
        _consignments = consignments;
        _availableCustody = availableCustody;
        _receipts = receipts;
        _releasedReceipts = releasedReceipts;
        _sales = sales;
        _performanceSales = performanceSales;
        _customerReturns = customerReturns;
        _staffReturns = staffReturns;
        _reconciliationRecords = accountRecords[0] ?? _reconciliationRecords;
        _remittanceRecords = accountRecords[1] ?? _remittanceRecords;
        if (accountRecords.any((records) => records == null)) {
          _error =
              'Could not refresh all pending work counts. Refresh shop to try again.';
        }
        _roles = roles;
        _auditEvents = audit;
        if (_customerOnly) {
          _workspace = null;
          _page = _ShopPage.storefront;
        } else {
          final permittedWorkspace = _onlyWorkspace;
          if (permittedWorkspace != null && _workspace != permittedWorkspace) {
            _workspace = permittedWorkspace;
            _page = _ShopPage.overview;
            _sellerScopeId = null;
            _salesSection = _SalesSection.history;
            _returnSection = _ReturnSection.customer;
            _reconciliationSection = _ReconciliationSection.staff;
          } else if (!_pages.contains(_page)) {
            _page = _ShopPage.overview;
          }
        }
      });
      if (accountRecords[0] != null) {
        _applyReconciliationRecords(accountRecords[0]!);
      }
    } catch (e) {
      if (mounted && revision == _dataRevision) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted && revision == _dataRevision) {
        setState(() => _loading = false);
      }
    }
  }

  List<_ShopPage> get _pages => _customerOnly
      ? [_ShopPage.storefront]
      : _managerWorkspace
      ? [
          _ShopPage.overview,
          if (_buyer) _ShopPage.itemTypes,
          if (_buyer) _ShopPage.catalog,
          if (_buyer || _shopManagement) _ShopPage.consignments,
          if (_shopManagement || _canViewMyAccount) _ShopPage.accounts,
          if (_shopManagement) _ShopPage.remittances,
          if (_shopManagement || _cashier || _hasPaymentHistory)
            _ShopPage.sales,
          if (_officePersonal && (_cashier || _hasPaymentHistory))
            _ShopPage.remittances,
          if (_shopManagement && (_cashier || _hasPaymentHistory))
            _ShopPage.personalRemittances,
          if (_reportViewer) _ShopPage.reports,
          if (_shopManagement ||
              _returnsOfficer ||
              _cashier ||
              _hasPaymentHistory)
            _ShopPage.returns,
          if (_canManageSellers || _shopManagement) _ShopPage.staff,
          if (_shopManagement) _ShopPage.audit,
        ]
      : [
          _ShopPage.overview,
          _ShopPage.storefront,
          if (_seller || _holder || _shopManagement) _ShopPage.consignments,
          if (!_releaseOnly) _ShopPage.sales,
          if (_goods || _holder || _seller || _hasReleaseHistory)
            _ShopPage.release,
          if (!_releaseOnly) _ShopPage.remittances,
          _ShopPage.returns,
          _ShopPage.accounts,
        ];

  String _label(_ShopPage page) => switch (page) {
    _ShopPage.overview => _personalWorkspace ? 'My dashboard' : 'Overview',
    _ShopPage.storefront => 'Items for sale',
    _ShopPage.itemTypes => 'Item types',
    _ShopPage.catalog => 'Inventory',
    _ShopPage.consignments => _countLabel(
      _sellerWorkspace ? 'My stock' : 'Stock handovers',
      _pendingHandovers,
    ),
    _ShopPage.release => _countLabel(
      'Release goods',
      _pendingReleaseCollections,
    ),
    _ShopPage.accounts => _countLabel(
      _sellerWorkspace ? 'My reconciliation' : 'Reconciliation',
      _pendingReconciliations,
    ),
    _ShopPage.remittances => _countLabel(
      _personalWorkspace ? 'My cash remittances' : 'Cash remittances',
      _pendingRemittances,
    ),
    _ShopPage.sales => _countLabel(
      _sellerWorkspace
          ? 'Sales & receipts'
          : _personalWorkspace
          ? 'My sales & receipts'
          : 'Sales',
      _pendingIssuedCollections,
    ),
    _ShopPage.reports => 'Reports',
    _ShopPage.returns => _returnPageLabel,
    _ShopPage.staff => 'Shop staff',
    _ShopPage.personalRemittances => _countLabel(
      'My cash remittances',
      _personalPendingRemittances,
    ),
    _ShopPage.audit => 'Audit trail',
  };

  String _countLabel(String label, int count) =>
      count > 0 ? '$label ($count)' : label;

  int get _pendingHandovers =>
      (_sellerWorkspace ? _scopedConsignments : _consignments)
          .where((row) => row['status'] == 'PENDING_ACCEPTANCE')
          .length;

  int get _pendingIssuedCollections => _personalWorkspace
      ? (_dashboard?['myPendingIssuedCollections'] as num?)?.toInt() ??
            _receipts
                .where((row) => _issuedByMe(row) && _awaitingCollection(row))
                .length
      : (_dashboard?['pendingPickups'] as num?)?.toInt() ??
            _receipts.where(_awaitingCollection).length;

  List<ShopJson> get _myPendingReplacements => _customerReturns
      .where(
        (row) =>
            row['status'] == 'REPLACEMENT_PENDING' &&
            row['replacementHolderId'] == _currentUserId,
      )
      .toList();

  int get _pendingReleaseCollections =>
      ((_dashboard?['myPendingReleaseCollections'] as num?)?.toInt() ??
          _receipts
              .where(
                (row) => _canReleaseReceipt(row) && _awaitingCollection(row),
              )
              .length) +
      _myPendingReplacements.length;

  int get _pendingStaffReconciliations => _reconciliationRecords
      .where(
        (row) =>
            row['staffId'] != _currentUserId &&
            pendingShopReconciliationStatuses.contains(row['status']) &&
            (row['status'] != 'REQUESTED' ||
                row['assignedCounterId'] == null ||
                row['assignedCounterId'] == _currentUserId),
      )
      .length;

  int get _pendingReconciliations => _sellerWorkspace
      ? _personalPendingReconciliations
      : (_shopManagement ? _pendingStaffReconciliations : 0) +
            (_canViewMyAccount ? _personalPendingReconciliations : 0);

  int get _pendingRemittances => _remittanceRecords
      .where(
        (row) =>
            (!_personalWorkspace ||
                row['senderId'] == _currentUserId ||
                row['recipientId'] == _currentUserId) &&
            row['status'] == 'PENDING_RECEIPT',
      )
      .length;

  int get _personalPendingReconciliations => _reconciliationRecords
      .where(
        (row) =>
            row['staffId'] == _currentUserId &&
            pendingShopReconciliationStatuses.contains(row['status']),
      )
      .length;
  int get _personalPendingRemittances => _remittanceRecords
      .where(
        (row) =>
            (row['senderId'] == _currentUserId ||
                row['recipientId'] == _currentUserId) &&
            row['status'] == 'PENDING_RECEIPT',
      )
      .length;

  int _pendingCustomerReturns(List<ShopJson> rows) => rows
      .where(
        (row) => const {
          'PENDING_APPROVAL',
          'REFUND_PENDING',
          'REPLACEMENT_PENDING',
        }.contains(row['status']),
      )
      .length;

  int _pendingStaffReturns(List<ShopJson> rows) =>
      rows.where((row) => row['status'] == 'PENDING_RECEIPT').length;

  String get _returnPageLabel {
    final label = _personalWorkspace ? 'My returns' : 'Returns';
    final customerReturns = _personalWorkspace
        ? _scopedCustomerReturns
        : _customerReturns;
    final staffReturns = _personalWorkspace
        ? _scopedStaffReturns
        : _staffReturns;
    return _countLabel(
      label,
      _pendingCustomerReturns(customerReturns) +
          _pendingStaffReturns(staffReturns),
    );
  }

  IconData _icon(_ShopPage page) => switch (page) {
    _ShopPage.overview => Icons.dashboard_outlined,
    _ShopPage.storefront => Icons.storefront_outlined,
    _ShopPage.itemTypes => Icons.category_outlined,
    _ShopPage.catalog => Icons.inventory_2_outlined,
    _ShopPage.consignments => Icons.move_to_inbox_outlined,
    _ShopPage.release => Icons.qr_code_scanner_outlined,
    _ShopPage.accounts => Icons.balance_outlined,
    _ShopPage.remittances => Icons.payments_outlined,
    _ShopPage.sales => Icons.analytics_outlined,
    _ShopPage.reports => Icons.summarize_outlined,
    _ShopPage.returns => Icons.assignment_return_outlined,
    _ShopPage.staff => Icons.manage_accounts_outlined,
    _ShopPage.personalRemittances => Icons.payments_outlined,
    _ShopPage.audit => Icons.history_outlined,
  };

  Future<void> _dialog(Widget child) async {
    if (_shopDialogOpen) return;
    _shopDialogOpen = true;
    try {
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => child,
      );
      if (changed == true && mounted) await _load();
    } finally {
      _shopDialogOpen = false;
    }
  }

  Future<void> _refreshOnNavigation() async {
    final inFlight = _navigationRefresh;
    if (inFlight != null && _navigationRevision == _dataRevision) {
      await inFlight;
      return;
    }
    final refresh = _load();
    _navigationRefresh = refresh;
    _navigationRevision = _dataRevision;
    try {
      await refresh;
    } finally {
      if (identical(_navigationRefresh, refresh)) {
        _navigationRefresh = null;
        _navigationRevision = null;
      }
    }
  }

  Future<void> _selectPage(_ShopPage page) async {
    if (_pageScroll.hasClients) _pageScroll.jumpTo(0);
    setState(() {
      _page = page;
      if (page == _ShopPage.accounts &&
          _managerWorkspace &&
          _sellerScopeId != null &&
          _sellerScopeId == _currentUserId) {
        _sellerScopeId = null;
        if (_canViewMyAccount) {
          _reconciliationSection = _ReconciliationSection.personal;
        }
      }
      _pageVisit++;
    });
    await Future.wait([
      _refreshOnNavigation(),
      if (page == _ShopPage.reports) _loadReport(),
    ]);
  }

  void _openWorkspace(_ShopWorkspace? workspace) {
    if ((workspace == _ShopWorkspace.manager && !_canOpenManager) ||
        (workspace == _ShopWorkspace.seller && !_canOpenSeller)) {
      return;
    }
    final target = workspace ?? _onlyWorkspace;
    if (_pageScroll.hasClients) _pageScroll.jumpTo(0);
    setState(() {
      _workspace = target;
      _page = _ShopPage.overview;
      _sellerScopeId = null;
      _salesSection = _SalesSection.history;
      _returnSection = _ReturnSection.customer;
      _reconciliationSection = _ReconciliationSection.staff;
    });
    if (target != null) unawaited(_refreshOnNavigation());
  }

  Widget _workspaceSelection() => LayoutBuilder(
    builder: (context, constraints) {
      final width = (constraints.maxWidth - 16) / 2;
      final cardWidth = width >= 300
          ? width.clamp(300.0, 520.0).toDouble()
          : constraints.maxWidth;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          if (_canOpenManager)
            SizedBox(
              width: cardWidth,
              child: _workspaceCard(
                title: 'Shop Office',
                description: _shopManagement
                    ? 'Manage inventory, staff and reconciliations. Receive payments when cashier access is enabled.'
                    : 'Receive payments and issue collection tokens. Manage your receipts and cash responsibility.',
                icon: Icons.manage_accounts_outlined,
                workspace: _ShopWorkspace.manager,
              ),
            ),
          if (_canOpenSeller)
            SizedBox(
              width: cardWidth,
              child: _workspaceCard(
                title: 'Seller',
                description: _seller
                    ? 'Receive your stock, sell items, release goods and account for your stock and money.'
                    : 'Receive assigned stock, release paid goods, return stock and request reconciliation.',
                icon: Icons.storefront_outlined,
                workspace: _ShopWorkspace.seller,
              ),
            ),
        ],
      );
    },
  );

  Widget _workspaceCard({
    required String title,
    required String description,
    required IconData icon,
    required _ShopWorkspace workspace,
  }) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: const Color(0xFFE8F2F0),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, size: 28, color: AppColors.green),
        ),
        const SizedBox(height: 18),
        Text(
          title,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(description, style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 24),
        FilledButton.icon(
          key: ValueKey('shop-open-${workspace.name}-workspace'),
          onPressed: () => _openWorkspace(workspace),
          icon: const Icon(Icons.arrow_forward),
          label: Text('Open $title'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_loading && _context == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _context == null) {
      return Center(
        child: _MessageCard(
          icon: Icons.storefront_outlined,
          title: 'School shop unavailable',
          message: _error!,
          action: TextButton(onPressed: _load, child: const Text('Try again')),
        ),
      );
    }
    final selectingWorkspace = !_customerOnly && _workspace == null;
    if (!selectingWorkspace && !_pages.contains(_page)) _page = _pages.first;
    return ActiveViewRefresh(
      enabled: !selectingWorkspace && !_customerOnly,
      onInteraction: false,
      onRefresh: _refreshPendingWork,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          controller: _pageScroll,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.storefront_outlined,
                  size: 34,
                  color: AppColors.green,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectingWorkspace || _customerOnly
                            ? 'School Shop'
                            : _managerWorkspace
                            ? 'Shop Office'
                            : 'Seller',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        selectingWorkspace
                            ? 'Choose your school shop workspace.'
                            : _sellerWorkspace
                            ? 'Your stock, sales and cash responsibility.'
                            : 'Inventory management and office payment collection.',
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                if (!selectingWorkspace && _canSwitchWorkspace)
                  TextButton.icon(
                    key: const ValueKey('shop-switch-workspace'),
                    onPressed: () => _openWorkspace(null),
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Switch workspace'),
                  ),
                IconButton(
                  tooltip: 'Refresh shop',
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (selectingWorkspace) _workspaceSelection(),
            if (!selectingWorkspace) ...[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: _pages
                    .map(
                      (page) => ChoiceChip(
                        key: ValueKey('shop-tab-${page.name}'),
                        tooltip: page == _ShopPage.sales
                            ? 'Paid orders awaiting collection'
                            : null,
                        avatar: Icon(_icon(page), size: 18),
                        label: Text(_label(page)),
                        selected: _page == page,
                        onSelected: (_) => _selectPage(page),
                      ),
                    )
                    .toList(),
              ),
              if ((_sellerWorkspace || _cashier) && _reconciliationLocked)
                Container(
                  key: const ValueKey('shop-reconciliation-freeze'),
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    border: Border.all(color: Colors.amber.shade300),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.pause_circle_outline,
                        color: Colors.amber.shade900,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Reconciliation in progress. ${_context?['reconciliationCounterName'] ?? 'An administrator'} is checking your stock and money. Selling, collection releases, stock handovers, returns and cash remittances are temporarily paused for you; other sellers can continue.',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_managerWorkspace &&
                  _canManageSellers &&
                  _sellerScopedPage) ...[
                const SizedBox(height: 14),
                _sellerScopeControl(),
              ],
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AppColors.red),
                  ),
                ),
              const SizedBox(height: 18),
              switch (_page) {
                _ShopPage.overview =>
                  _sellerWorkspace ? _sellerOverview() : _overview(),
                _ShopPage.storefront => _storefront(),
                _ShopPage.itemTypes => _itemTypesPage(),
                _ShopPage.catalog => _catalog(),
                _ShopPage.consignments => _consignmentList(),
                _ShopPage.release => _release(),
                _ShopPage.accounts => _reconciliationPage(),
                _ShopPage.remittances => _cashRemittances(),
                _ShopPage.sales => _salesPage(),
                _ShopPage.reports => _reportsPage(),
                _ShopPage.returns => _returnsPage(),
                _ShopPage.staff => _shopStaffPage(),
                _ShopPage.personalRemittances => _cashRemittances(
                  personal: true,
                ),
                _ShopPage.audit => _auditPage(),
              },
            ],
          ],
        ),
      ),
    );
  }

  Widget _sellerScopeControl() => Container(
    key: const ValueKey('shop-seller-scope-bar'),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFF3F7F6),
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        const Icon(Icons.manage_search_outlined, color: AppColors.green),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Management view',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(
                _sellerScopeId == null
                    ? 'Showing activity for all shop staff'
                    : 'Showing only ${_scopedSeller?['name'] ?? 'the selected seller'}',
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ),
        OutlinedButton.icon(
          key: const ValueKey('shop-choose-seller-scope'),
          onPressed: _chooseSellerScope,
          icon: const Icon(Icons.person_search_outlined),
          label: Text(
            _sellerScopeId == null
                ? 'All shop staff'
                : '${_scopedSeller?['name'] ?? 'Selected staff member'}',
          ),
        ),
        if (_sellerScopeId != null) ...[
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Show all shop staff',
            onPressed: () => setState(() => _sellerScopeId = null),
            icon: const Icon(Icons.close),
          ),
        ],
      ],
    ),
  );

  Future<void> _chooseSellerScope() async {
    final selected = await showDialog<int>(
      context: context,
      builder: (_) => _SellerScopeDialog(
        sellers: _page == _ShopPage.accounts
            ? _shopStaffRows
                  .where((row) => row['userId'] != _currentUserId)
                  .toList()
            : _shopStaffRows,
        selectedSellerId: _sellerScopeId,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() => _sellerScopeId = selected == -1 ? null : selected);
  }

  Widget _sellerOverview() {
    final stock = _scopedConsignments;
    final issued = _receipts.where(_issuedByMe);
    final available = stock
        .where((row) => row['status'] == 'ACTIVE')
        .fold<num>(
          0,
          (total, row) => total + (row['availableQuantity'] as num? ?? 0),
        );
    final pendingHandovers = _pendingHandovers;
    final pendingCollections = _pendingReleaseCollections;
    final totalSales = _scopedSales
        .where((sale) => sale['status'] != 'CANCELLED')
        .fold<num>(
          0,
          (total, sale) =>
              total +
              (sale['netAmount'] as num? ?? sale['totalAmount'] as num? ?? 0),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!_seller && _context?['canReceiveStock'] == true) ...[
          const _MessageCard(
            icon: Icons.qr_code_scanner_outlined,
            title: 'Release-only seller',
            message:
                'Receive assigned stock and release goods against a paid collection token.',
          ),
          const SizedBox(height: 16),
        ],
        if (!_seller && _context?['canReceiveStock'] != true) ...[
          _MessageCard(
            icon: Icons.person_add_alt_1_outlined,
            title: 'Seller access required to make sales',
            message: _shopManagement
                ? 'Assign yourself Seller access in Shop Office → Shop staff to receive and sell your own stock.'
                : 'Ask your shop manager to enable selling if you need to receive payments.',
            action: _shopManagement
                ? TextButton(
                    onPressed: () {
                      _openWorkspace(_ShopWorkspace.manager);
                      _selectPage(_ShopPage.staff);
                    },
                    child: const Text('Manage shop staff'),
                  )
                : null,
          ),
          const SizedBox(height: 16),
        ],
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Metric(
              'My available stock',
              '$available',
              Icons.inventory_outlined,
              AppColors.green,
            ),
            if (!_releaseOnly)
              _Metric(
                'My sales total',
                _money(totalSales),
                Icons.payments_outlined,
                AppColors.green,
              ),
            if (!_releaseOnly)
              _Metric(
                'My issued receipts',
                '${issued.length}',
                Icons.receipt_long_outlined,
                AppColors.blue,
              ),
            _Metric(
              'Pending stock handovers',
              '$pendingHandovers',
              Icons.move_to_inbox_outlined,
              AppColors.amber,
            ),
            _Metric(
              'My pending pickups',
              '$pendingCollections',
              Icons.local_shipping_outlined,
              AppColors.amber,
            ),
          ],
        ),
        if (!_releaseOnly) ...[
          const SizedBox(height: 8),
          Text(
            'Sales total follows the date range in Sales & receipts.',
            style: const TextStyle(color: AppColors.muted),
          ),
        ],
      ],
    );
  }

  Widget _overview() {
    final d = _dashboard ?? {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (_admin || _buyer)
              _Metric(
                'Available stock',
                '${d['centralAvailable'] ?? 0}',
                Icons.inventory_outlined,
                AppColors.green,
              ),
            if (_admin || _buyer || _goods)
              _Metric(
                'Reserved for pickup',
                '${d['reserved'] ?? 0}',
                Icons.hourglass_top_outlined,
                AppColors.blue,
              ),
            if (_officePersonal)
              _Metric(
                'My payments received',
                _money(d['revenue']),
                Icons.payments_outlined,
                AppColors.green,
              ),
            if (_shopManagement || _buyer)
              _Metric(
                'Sales total',
                _money(d['revenue']),
                Icons.payments_outlined,
                AppColors.green,
              ),
            if (_sensitiveFinancials)
              _Metric(
                'Profit total',
                _money(d['profit']),
                Icons.trending_up_outlined,
                AppColors.blue,
              ),
            if (_admin)
              _Metric(
                'Stock received value',
                _money(d['receivedStockValue'] ?? d['purchasedCost']),
                Icons.shopping_cart_outlined,
                AppColors.blue,
              ),
            if (_admin || _cashier || _goods)
              _Metric(
                'Pending pickups',
                '${d['pendingPickups'] ?? 0}',
                Icons.local_shipping_outlined,
                AppColors.amber,
              ),
            if (_admin || _buyer || _seller)
              _Metric(
                'Needs attention',
                '${(_admin || _buyer) ? '${(d['lowStock'] as num?)?.toInt() ?? 0} low · ' : ''}${(d['flaggedReconciliations'] as num?)?.toInt() ?? 0} variance',
                Icons.warning_amber_outlined,
                AppColors.red,
              ),
          ],
        ),
        const SizedBox(height: 18),
        if ((_admin || _buyer) &&
            (d['lowStockItems'] as List? ?? []).isNotEmpty)
          _Panel(
            title: 'Low stock',
            subtitle: 'Available quantity is at or below the item threshold.',
            child: Column(
              children: _maps(d['lowStockItems'])
                  .map(
                    (i) => ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.warning_amber,
                        color: AppColors.amber,
                      ),
                      title: Text('${i['displayName']}'),
                      subtitle: Text(
                        '${i['availableQuantity']} ${i['unitOfMeasure']} available',
                      ),
                      trailing: Text('Reorder at ${i['lowStockThreshold']}'),
                    ),
                  )
                  .toList(),
            ),
          ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            if (_shopManagement || _buyer)
              SizedBox(
                width: 430,
                child: _Panel(
                  title: 'Popular items',
                  subtitle: 'Highest quantities sold.',
                  child: _maps(d['topItems']).isEmpty
                      ? const _Empty('No sales recorded yet.')
                      : _popularItems(_maps(d['topItems'])),
                ),
              ),
            if (_shopManagement || _buyer)
              SizedBox(
                width: 560,
                child: _Panel(
                  title: 'Stock holder responsibility',
                  subtitle:
                      'Stock still held and the value of goods released. Payment responsibility is recorded separately.',
                  child: _maps(d['sellerLiability']).isEmpty
                      ? const _Empty(
                          'No stock is currently assigned to sellers.',
                        )
                      : _sellerResponsibility(
                          _maps(d['sellerLiability']).take(8).toList(),
                        ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _popularItems(List<ShopJson> rows) {
    final largest = rows
        .map((row) => (row['quantity'] as num?)?.toDouble() ?? 0)
        .fold<double>(1, (current, value) => value > current ? value : current);
    return Column(
      children: [
        for (var index = 0; index < rows.length; index++) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: index == 0
                        ? AppColors.green.withValues(alpha: .12)
                        : AppColors.blue.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: index == 0 ? AppColors.green : AppColors.muted,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${rows[index]['item']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          minHeight: 5,
                          value:
                              ((rows[index]['quantity'] as num?)?.toDouble() ??
                                  0) /
                              largest,
                          backgroundColor: AppColors.border,
                          color: AppColors.green,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Text(
                  '${rows[index]['quantity']} sold',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          if (index != rows.length - 1)
            const Divider(height: 1, color: AppColors.border),
        ],
      ],
    );
  }

  Widget _sellerResponsibility(List<ShopJson> rows) => Column(
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.green.withValues(alpha: .06),
          borderRadius: BorderRadius.circular(9),
        ),
        child: const Row(
          children: [
            Expanded(flex: 3, child: Text('SELLER')),
            Expanded(flex: 3, child: Text('ITEM')),
            Expanded(child: Text('LEFT', textAlign: TextAlign.right)),
            SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Text('RELEASED VALUE', textAlign: TextAlign.right),
            ),
          ],
        ),
      ),
      for (var index = 0; index < rows.length; index++) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  '${rows[index]['seller']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Expanded(
                flex: 3,
                child: Text(
                  '${rows[index]['item']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
              Expanded(
                child: Text(
                  '${rows[index]['remaining']}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Text(
                  _money(rows[index]['expectedCash']),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: AppColors.green,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (index != rows.length - 1)
          const Divider(height: 1, color: AppColors.border),
      ],
    ],
  );

  Widget _itemTypesPage() => _Panel(
    title: 'Item types',
    subtitle:
        'Reusable item definitions. Quantities are recorded separately when stock is received.',
    action: FilledButton.icon(
      key: const ValueKey('shop-add-item-type'),
      onPressed: () =>
          _dialog(_ItemDialog(api: widget.api, contextData: _context!)),
      icon: const Icon(Icons.add),
      label: const Text('Add item type'),
    ),
    child: _items.isEmpty
        ? const _Empty(
            'No item types yet. Add the first reusable item definition.',
          )
        : _ModernShopTable<ShopJson>(
            tableKey: 'shop-item-types-table',
            rows: _items,
            rowKey: (item) => 'shop-item-type-${item['id']}',
            columns: [
              _ShopTableColumn(
                label: 'Item type',
                sortValue: (item) => item['displayName'],
                cell: (item) => Text(
                  '${item['displayName']}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              _ShopTableColumn(
                label: 'Item code',
                sortValue: (item) => item['sku'],
                cell: (item) => Text(displayPublicIds('${item['sku']}')),
              ),
              _ShopTableColumn(
                label: 'Category',
                sortValue: (item) => item['category'],
                cell: (item) => Text('${item['category']}'),
              ),
              _ShopTableColumn(
                label: 'Unit',
                sortValue: (item) => item['unitOfMeasure'],
                cell: (item) => Text('${item['unitOfMeasure']}'),
              ),
              _ShopTableColumn(
                label: 'Low-stock alert',
                numeric: true,
                sortValue: (item) => item['lowStockThreshold'],
                cell: (item) => Text('${item['lowStockThreshold'] ?? 0}'),
              ),
              _ShopTableColumn(
                label: 'Status',
                sortValue: (item) => item['active'] == false ? 1 : 0,
                cell: (item) => Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(item['active'] == false ? 'Archived' : 'Active'),
                  backgroundColor:
                      (item['active'] == false
                              ? AppColors.muted
                              : AppColors.green)
                          .withValues(alpha: .1),
                ),
              ),
              _ShopTableColumn(
                label: 'Actions',
                cell: (item) => PopupMenuButton<String>(
                  key: ValueKey('shop-item-type-actions-${item['id']}'),
                  tooltip: 'Item type actions',
                  icon: const Icon(Icons.more_horiz_rounded),
                  onSelected: (action) {
                    if (action == 'edit') {
                      _dialog(
                        _ItemDialog(
                          api: widget.api,
                          contextData: _context!,
                          item: item,
                        ),
                      );
                      return;
                    }
                    _setItemTypeActive(item, item['active'] == false);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      key: ValueKey('shop-edit-item-type-${item['id']}'),
                      value: 'edit',
                      child: const ListTile(
                        dense: true,
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Edit item type'),
                      ),
                    ),
                    PopupMenuItem(
                      key: ValueKey(
                        item['active'] == false
                            ? 'shop-restore-item-type-${item['id']}'
                            : 'shop-archive-item-type-${item['id']}',
                      ),
                      value: 'toggle-active',
                      child: ListTile(
                        dense: true,
                        leading: Icon(
                          item['active'] == false
                              ? Icons.restore_outlined
                              : Icons.archive_outlined,
                        ),
                        title: Text(
                          item['active'] == false
                              ? 'Restore item type'
                              : 'Archive item type',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
  );

  ShopJson _itemTypePayload(ShopJson item, bool active) => {
    'name': item['name'],
    'category': item['category'],
    'sku': item['sku'],
    'unitOfMeasure': item['unitOfMeasure'],
    'parentItemId': item['parentItemId'],
    'variantLabel': item['variantLabel'],
    'costPrice': item['costPrice'],
    'sellingPrice': item['sellingPrice'],
    'lowStockThreshold': item['lowStockThreshold'],
    'active': active,
    'version': item['version'],
  };

  Future<void> _setItemTypeActive(ShopJson item, bool active) async {
    final total = ((item['totalOnHand'] ?? item['centralQuantity'] ?? 0) as num)
        .toInt();
    if (!active && total > 0) {
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Item type still has stock'),
          scrollable: true,
          content: ShopReviewText(
            prefix: '${item['displayName']} has ',
            value: '$total ${item['unitOfMeasure']}',
            suffix:
                ' on hand. Return, sell, or adjust that stock before archiving the item type.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(active ? 'Restore item type?' : 'Archive item type?'),
        scrollable: true,
        content: ShopReviewText(
          value: '${item['displayName']}',
          suffix: active
              ? ' will become available for new stock receipts and sales again.'
              : ' will be hidden from new stock receipts and sales. Its history will be preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(active ? 'Restore' : 'Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.saveItem(
        _itemTypePayload(item, active),
        id: item['id'] as int,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              active ? 'Item type restored.' : 'Item type archived.',
            ),
          ),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    }
  }

  Widget _storefront() => _Panel(
    title: 'Items available for sale',
    subtitle: 'Browse the school shop catalogue and current selling prices.',
    action: SegmentedButton<bool>(
      segments: const [
        ButtonSegment(
          value: true,
          icon: Icon(Icons.grid_view_rounded),
          label: Text('Grid'),
        ),
        ButtonSegment(
          value: false,
          icon: Icon(Icons.view_list_rounded),
          label: Text('List'),
        ),
      ],
      selected: {_storefrontGrid},
      onSelectionChanged: (value) =>
          setState(() => _storefrontGrid = value.first),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const ValueKey('shop-storefront-search'),
          onChanged: (value) => setState(() => _storefrontSearch = value),
          decoration: const InputDecoration(
            hintText: 'Search items by name, code, or category',
            prefixIcon: Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height: 14),
        if (_inventoryItems.isEmpty)
          const _Empty('No items have been stocked for sale yet.')
        else if (_storefrontItems.isEmpty)
          const _Empty('No items match your search.')
        else if (_storefrontGrid)
          _storefrontTiles()
        else
          _ModernShopTable<ShopJson>(
            tableKey: 'shop-storefront-table',
            rows: _storefrontItems,
            initialSortColumn: 0,
            rowKey: (item) => 'shop-storefront-item-${item['id']}',
            columns: [
              _ShopTableColumn(
                label: 'Item',
                sortValue: (item) => item['displayName'] ?? item['name'],
                cell: (item) => Text(
                  '${item['displayName'] ?? item['name'] ?? 'Shop item'}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              _ShopTableColumn(
                label: 'Price',
                numeric: true,
                sortValue: (item) => item['sellingPrice'] ?? 0,
                cell: (item) => Text(
                  _money(item['sellingPrice']),
                  style: const TextStyle(
                    color: AppColors.green,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _ShopTableColumn(
                label: 'Availability',
                sortValue: _inventoryAvailable,
                cell: (item) {
                  final available = _inventoryAvailable(item);
                  final inStock = available > 0;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        inStock
                            ? Icons.check_circle_outline
                            : Icons.cancel_outlined,
                        size: 17,
                        color: inStock ? AppColors.green : AppColors.red,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        inStock ? '$available available' : 'Out of stock',
                        style: TextStyle(
                          color: inStock ? AppColors.green : AppColors.red,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
      ],
    ),
  );

  Widget _storefrontTiles() => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 1050
          ? 4
          : constraints.maxWidth >= 720
          ? 3
          : constraints.maxWidth >= 460
          ? 2
          : 1;
      final width = (constraints.maxWidth - ((columns - 1) * 12)) / columns;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: _storefrontItems.map((item) {
          final available = _inventoryAvailable(item);
          final inStock = available > 0;
          return Container(
            key: ValueKey('shop-storefront-tile-${item['id']}'),
            width: width,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 120,
                  width: double.infinity,
                  color: AppColors.green.withValues(alpha: .08),
                  child: const Icon(
                    Icons.shopping_bag_outlined,
                    size: 42,
                    color: AppColors.green,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item['displayName'] ?? item['name'] ?? 'Shop item'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _money(item['sellingPrice']),
                        style: const TextStyle(
                          color: AppColors.green,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(
                            inStock
                                ? Icons.check_circle_outline
                                : Icons.cancel_outlined,
                            size: 17,
                            color: inStock ? AppColors.green : AppColors.red,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            inStock ? '$available available' : 'Out of stock',
                            style: TextStyle(
                              color: inStock ? AppColors.green : AppColors.red,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      );
    },
  );

  Widget _catalog() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<_InventorySection>(
          key: const ValueKey('shop-inventory-sections'),
          segments: [
            ButtonSegment(
              value: _InventorySection.current,
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Current stock'),
            ),
            ButtonSegment(
              value: _InventorySection.quarantine,
              icon: const Icon(Icons.warning_amber_outlined),
              label: Text(_countLabel('Quarantine', _quarantinedItems.length)),
            ),
            if (_context?['canAdjustInventory'] == true)
              ButtonSegment(
                value: _InventorySection.adjustments,
                icon: const Icon(Icons.tune_outlined),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Adjustments'),
                    if (_inventoryAdjustments.any(
                      (row) => row['status'] == 'PENDING_APPROVAL',
                    )) ...[
                      const SizedBox(width: 6),
                      Badge(
                        label: Text(
                          '${_inventoryAdjustments.where((row) => row['status'] == 'PENDING_APPROVAL').length}',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const ButtonSegment(
              value: _InventorySection.history,
              icon: Icon(Icons.history_outlined),
              label: Text('Stock history'),
            ),
          ],
          selected: {_inventorySection},
          onSelectionChanged: (value) {
            setState(() => _inventorySection = value.first);
            unawaited(_refreshOnNavigation());
          },
        ),
      ),
      const SizedBox(height: 14),
      if (_inventorySection == _InventorySection.current) ...[
        _Panel(
          title: 'Current inventory',
          subtitle:
              'Central and seller quantities show physical custody. Available stock excludes reservations and items held for inspection.',
          action: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey('shop-add-stock'),
                onPressed: () => _dialog(
                  _PurchaseDialog(
                    api: widget.api,
                    items: _activeItems,
                    contextData: _context!,
                  ),
                ),
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('Add stock'),
              ),
            ],
          ),
          child: _inventoryItems.isEmpty
              ? _Empty(
                  _activeItems.isEmpty
                      ? 'No active item types are available. Add or restore one in Item types.'
                      : 'No stock received yet. Select Add stock to receive your first items.',
                )
              : _ModernShopTable<ShopJson>(
                  tableKey: 'shop-inventory-table',
                  rows: _inventoryItems,
                  showHorizontalScrollbar: true,
                  initialSortColumn: 1,
                  initialSortAscending: false,
                  rowKey: (item) => 'shop-item-${item['id']}',
                  onRowTap: _showInventoryDetails,
                  columns: [
                    _ShopTableColumn(
                      label: 'Item',
                      sortValue: (item) => item['displayName'],
                      cell: (item) => Row(
                        children: [
                          if (item['lowStock'] == true)
                            const Padding(
                              padding: EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.warning_amber,
                                size: 18,
                                color: AppColors.amber,
                              ),
                            ),
                          Flexible(child: Text('${item['displayName']}')),
                          if (_isNewInventoryItem(item)) ...[
                            const SizedBox(width: 8),
                            Container(
                              key: ValueKey('shop-new-item-${item['id']}'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.blue.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Text(
                                'New',
                                style: TextStyle(
                                  color: AppColors.blue,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    _ShopTableColumn(
                      label: 'Date added',
                      sortValue: (item) => _dateValue(item['createdAt']),
                      cell: (item) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _dateLabel(item['createdAt']),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (_timeLabel(item['createdAt']).isNotEmpty)
                            Text(
                              _timeLabel(item['createdAt']),
                              style: const TextStyle(
                                color: AppColors.muted,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    _ShopTableColumn(
                      label: 'Central stock',
                      numeric: true,
                      sortValue: _inventoryCentralStock,
                      cell: (item) => Text(
                        '${_inventoryCentralStock(item)} ${item['unitOfMeasure']}',
                      ),
                    ),
                    _ShopTableColumn(
                      label: 'Stock with sellers',
                      numeric: true,
                      sortValue: _inventorySellerStock,
                      cell: (item) => Text(
                        '${_inventorySellerStock(item)} ${item['unitOfMeasure']}',
                      ),
                    ),
                    _ShopTableColumn(
                      label: 'Available to sell',
                      numeric: true,
                      sortValue: _inventoryAvailable,
                      cell: (item) => Text(
                        '${_inventoryAvailable(item)} ${item['unitOfMeasure']}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    _ShopTableColumn(
                      label: 'Total stock',
                      numeric: true,
                      sortValue: _inventoryTotalStock,
                      cell: (item) => Text(
                        '${_inventoryTotalStock(item)} ${item['unitOfMeasure']}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    _ShopTableColumn(
                      label: 'Held for inspection',
                      numeric: true,
                      sortValue: _inventoryInspectionStock,
                      cell: (item) => Text(
                        '${_inventoryInspectionStock(item)} ${item['unitOfMeasure']}',
                        style: TextStyle(
                          color: _inventoryInspectionStock(item) > 0
                              ? AppColors.amber
                              : AppColors.muted,
                        ),
                      ),
                    ),
                    _ShopTableColumn(
                      label: 'Stock status',
                      sortValue: (item) => _inventoryStatusRank(item),
                      cell: _inventoryStatusChip,
                    ),
                    _ShopTableColumn(label: 'Actions', cell: _inventoryActions),
                  ],
                ),
        ),
      ] else if (_inventorySection == _InventorySection.quarantine)
        _quarantinePanel()
      else if (_inventorySection == _InventorySection.adjustments)
        _inventoryAdjustmentsPanel()
      else
        _stockHistoryPanel(),
    ],
  );

  Widget _quarantinePanel() => _Panel(
    title: 'Quarantine',
    subtitle:
        'Damaged, unsellable or questionable stock held for inspection. These quantities are unavailable to sell.',
    action: FilledButton.icon(
      key: const ValueKey('shop-move-to-quarantine'),
      onPressed: _quarantineCandidates.isEmpty
          ? null
          : () => _moveToQuarantine(),
      icon: const Icon(Icons.warning_amber_outlined),
      label: const Text('Move to quarantine'),
    ),
    child: _quarantinedItems.isEmpty
        ? const _Empty('No stock is held for inspection.')
        : _ModernShopTable<ShopJson>(
            tableKey: 'shop-quarantine-table',
            rows: _quarantinedItems,
            initialSortColumn: 1,
            initialSortAscending: false,
            showHorizontalScrollbar: true,
            rowKey: (item) => "shop-quarantined-item-${item['id']}",
            columns: [
              _ShopTableColumn(
                label: 'Item',
                sortValue: (item) => item['displayName'],
                cell: (item) => Text('${item['displayName']}'),
              ),
              _ShopTableColumn(
                label: 'Quarantined quantity',
                numeric: true,
                sortValue: _inventoryInspectionStock,
                cell: (item) => Text(
                  "${_inventoryInspectionStock(item)} ${item['unitOfMeasure']}",
                  style: const TextStyle(
                    color: AppColors.amber,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _ShopTableColumn(
                label: 'Actions',
                cell: (item) => FilledButton.tonal(
                  key: ValueKey('shop-restore-quarantine-${item['id']}'),
                  onPressed: () => _restoreQuarantinedStock(item),
                  child: const Text('Return to inventory'),
                ),
              ),
            ],
          ),
  );

  Widget _stockHistoryPanel() => _Panel(
    title: 'Stock history',
    subtitle:
        'Every change to stock, including receipts, staff issues, reservations, releases, returns and adjustments.',
    child: _stockMovements.isEmpty
        ? const _Empty('No stock movements have been recorded yet.')
        : _ModernShopTable<ShopJson>(
            tableKey: 'shop-stock-history-table',
            rows: _stockMovements,
            initialSortColumn: 0,
            initialSortAscending: false,
            rowKey: (row) => 'shop-stock-movement-${row['id']}',
            onRowTap: _showStockMovementDetails,
            columns: [
              _ShopTableColumn(
                label: 'Date',
                sortValue: (row) => _dateValue(row['occurredAt']),
                cell: (row) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _dateLabel(row['occurredAt']),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      _timeLabel(row['occurredAt']),
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              _ShopTableColumn(
                label: 'Movement',
                sortValue: (row) => row['movement'],
                cell: _stockMovementChip,
              ),
              _ShopTableColumn(
                label: 'Details',
                sortValue: (row) => row['details'],
                cell: (row) => ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Text(
                    '${row['details'] ?? 'No additional details'}',
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                ),
              ),
              _ShopTableColumn(
                label: 'Recorded by',
                sortValue: (row) => row['recordedBy'],
                cell: (row) => Text('${row['recordedBy']}'),
              ),
              _ShopTableColumn(
                label: 'Reference',
                sortValue: (row) => row['reference'],
                cell: (row) => Text(displayPublicIds('${row['reference']}')),
              ),
            ],
          ),
  );

  Widget _stockMovementChip(ShopJson row) {
    final effect = '${row['effect']}';
    final color = switch (effect) {
      'INCREASE' || 'RESTORED' => AppColors.green,
      'DECREASE' => AppColors.red,
      'RESERVED' || 'ADJUSTMENT' => AppColors.amber,
      _ => AppColors.blue,
    };
    final icon = switch (effect) {
      'INCREASE' || 'RESTORED' => Icons.add_circle_outline,
      'DECREASE' => Icons.remove_circle_outline,
      'RESERVED' => Icons.hourglass_top_outlined,
      'CONFIRMED' => Icons.check_circle_outline,
      'ADJUSTMENT' => Icons.tune_outlined,
      _ => Icons.swap_horiz_outlined,
    };
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, size: 16, color: color),
      label: Text('${row['movement']}'),
      backgroundColor: color.withValues(alpha: .1),
      side: BorderSide(color: color.withValues(alpha: .25)),
    );
  }

  Future<void> _showStockMovementDetails(ShopJson movement) async {
    if ({'STOCK_RECEIPT', 'PURCHASE'}.contains(movement['entityType'])) {
      final receipt = _purchases.cast<ShopJson?>().firstWhere(
        (row) => row?['id'] == movement['entityId'],
        orElse: () => null,
      );
      if (receipt != null) {
        await _showPurchaseDetails(receipt);
        return;
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${movement['movement']}'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${movement['details'] ?? 'No additional details'}',
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              _InventoryInfo(
                label: 'Recorded by',
                value: '${movement['recordedBy']}',
              ),
              const SizedBox(height: 12),
              _InventoryInfo(
                label: 'Date and time',
                value:
                    '${_dateLabel(movement['occurredAt'])} · ${_timeLabel(movement['occurredAt'])}',
              ),
              const SizedBox(height: 12),
              _InventoryInfo(
                label: 'Reference',
                value: '${movement['reference']}',
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  int _inventoryCentralStock(ShopJson item) =>
      ((item['unassignedQuantity'] ?? item['centralQuantity']) as num?)
          ?.toInt() ??
      ((item['availableQuantity'] as num?)?.toInt() ?? 0) +
          ((item['reservedQuantity'] as num?)?.toInt() ?? 0) +
          ((item['transferReservedQuantity'] as num?)?.toInt() ?? 0);

  int _inventorySellerStock(ShopJson item) =>
      (item['heldQuantity'] as num?)?.toInt() ??
      _maps(item['holders']).fold<int>(
        0,
        (sum, holder) => sum + ((holder['quantity'] as num?)?.toInt() ?? 0),
      );

  int _inventoryTotalStock(ShopJson item) =>
      (item['totalOnHand'] as num?)?.toInt() ??
      _inventoryCentralStock(item) +
          _inventorySellerStock(item) +
          ((item['quarantinedQuantity'] as num?)?.toInt() ?? 0);

  int _inventoryAvailable(ShopJson item) {
    final available = item['schoolAvailableQuantity'];
    if (available is num) return available.toInt();

    // Older inventory responses may only supply the custody and reservation totals.
    final totalReserved = item['totalReservedQuantity'];
    if (totalReserved is num) {
      return _inventoryTotalStock(item) -
          ((item['quarantinedQuantity'] as num?)?.toInt() ?? 0) -
          totalReserved.toInt();
    }

    final centralAvailable =
        (item['availableQuantity'] as num?)?.toInt() ??
        _inventoryCentralStock(item) -
            ((item['reservedQuantity'] as num?)?.toInt() ?? 0) -
            ((item['transferReservedQuantity'] as num?)?.toInt() ?? 0);
    final holders = _maps(item['holders']);
    final sellerAvailable = holders.isEmpty
        ? _inventorySellerStock(item)
        : holders.fold<int>(0, (sum, holder) {
            final available =
                (holder['availableQuantity'] as num?)?.toInt() ??
                ((holder['quantity'] as num?)?.toInt() ?? 0) -
                    ((holder['reservedQuantity'] as num?)?.toInt() ?? 0) -
                    ((holder['returnReservedQuantity'] as num?)?.toInt() ?? 0);
            return sum + available;
          });
    return centralAvailable + sellerAvailable;
  }

  bool _isNewInventoryItem(ShopJson item) {
    final createdAt = _shopDate(item['createdAt']);
    if (createdAt == null) return false;
    final age = DateTime.now().difference(createdAt);
    return !age.isNegative && age < const Duration(hours: 24);
  }

  int _inventoryStatusRank(ShopJson item) {
    final available = _inventoryAvailable(item);
    if (available <= 0) return 0;
    final threshold = (item['lowStockThreshold'] as num?)?.toInt() ?? 0;
    return available <= threshold ? 1 : 2;
  }

  Widget _inventoryStatusChip(ShopJson item) {
    final rank = _inventoryStatusRank(item);
    final label = switch (rank) {
      0 => 'Out of stock',
      1 => 'Low stock',
      _ => 'Healthy',
    };
    final color = switch (rank) {
      0 => AppColors.red,
      1 => AppColors.amber,
      _ => AppColors.green,
    };
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(
        rank == 2 ? Icons.check_circle_outline : Icons.warning_amber_rounded,
        size: 16,
        color: color,
      ),
      label: Text(label),
      backgroundColor: color.withValues(alpha: .1),
      side: BorderSide(color: color.withValues(alpha: .25)),
    );
  }

  bool _hasPendingInventoryAdjustment(ShopJson item) =>
      _inventoryAdjustments.any(
        (request) =>
            request['itemId'] == item['id'] &&
            request['status'] == 'PENDING_APPROVAL',
      );

  bool _canIssueInventoryItem(ShopJson item) =>
      _buyer &&
      item['active'] == true &&
      item['id'] != null &&
      ((item['availableQuantity'] as num?)?.toInt() ?? 0) > 0;

  String _issueInventoryLabel(ShopJson item) {
    if (item['active'] != true) return 'Prepare handover — item is archived';
    if (((item['availableQuantity'] as num?)?.toInt() ?? 0) <= 0) {
      return 'Prepare handover — none available in central store';
    }
    return 'Prepare handover';
  }

  Widget _inventoryActions(ShopJson item) => PopupMenuButton<String>(
    key: ValueKey('shop-inventory-actions-${item['id']}'),
    tooltip: 'Inventory actions',
    icon: const Icon(Icons.more_horiz_rounded),
    onSelected: (action) {
      if (action == 'details') {
        _showInventoryDetails(item);
      } else if (action == 'price') {
        _dialog(_SellingPriceDialog(api: widget.api, item: item));
      } else if (action == 'holders') {
        _showInventoryHolders(item);
      } else if (action == 'issue') {
        _dialog(
          _ConsignmentDialog(
            api: widget.api,
            contextData: _context!,
            items: _activeItems,
            roles: _roles,
            initialItem: item,
          ),
        );
      } else if (action == 'quarantine') {
        _moveToQuarantine(item);
      } else if (action == 'adjust') {
        _dialog(
          _InventoryAdjustmentDialog(
            api: widget.api,
            item: item,
            contextData: _context!,
          ),
        );
      }
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'details', child: Text('View details')),
      if (_buyer)
        const PopupMenuItem(
          value: 'price',
          child: Text('Change selling price'),
        ),
      if (_buyer)
        PopupMenuItem(
          value: _canIssueInventoryItem(item) ? 'issue' : null,
          enabled: _canIssueInventoryItem(item),
          child: Text(_issueInventoryLabel(item)),
        ),
      if (_canIssueInventoryItem(item))
        const PopupMenuItem(
          value: 'quarantine',
          child: Text('Move to quarantine'),
        ),
      if (((item['heldQuantity'] as num?)?.toInt() ?? 0) > 0)
        const PopupMenuItem(
          value: 'holders',
          child: Text('View stock holders'),
        ),
      if (_context?['canAdjustInventory'] == true)
        PopupMenuItem(
          value: _hasPendingInventoryAdjustment(item) ? null : 'adjust',
          child: Text(
            _hasPendingInventoryAdjustment(item)
                ? 'Adjustment awaiting approval'
                : 'Request adjustment',
          ),
        ),
    ],
  );

  Future<void> _showInventoryDetails(ShopJson item) => showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final unit = '${item['unitOfMeasure'] ?? 'items'}';
      final held = _inventorySellerStock(item);
      final total = _inventoryTotalStock(item);
      final central = _inventoryCentralStock(item);
      final customerReserved = ((item['customerReservedQuantity'] ?? 0) as num)
          .toInt();
      final awaitingHandover = ((item['pendingTransferQuantity'] ?? 0) as num)
          .toInt();
      final awaitingReturn = ((item['pendingReturnQuantity'] ?? 0) as num)
          .toInt();
      final quarantined = ((item['quarantinedQuantity'] ?? 0) as num).toInt();
      final costBatches = _maps(item['costBatches']);
      final pending = _inventoryAdjustments
          .where((request) => request['itemId'] == item['id'])
          .toList();
      return AlertDialog(
        title: Text('${item['displayName']}'),
        content: SizedBox(
          width: 720,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _inventoryStatusChip(item),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        displayPublicIds(
                          '${item['sku']} · ${item['category']}',
                        ),
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _InventoryQuantityCard(
                      label: 'Central store',
                      value: '$central $unit',
                    ),
                    _InventoryQuantityCard(
                      label: 'With staff',
                      value: '$held $unit',
                    ),
                    _InventoryQuantityCard(
                      label: 'Reserved for customers',
                      value: '$customerReserved $unit',
                    ),
                    _InventoryQuantityCard(
                      label: 'Awaiting handover',
                      value: '$awaitingHandover $unit',
                    ),
                    _InventoryQuantityCard(
                      label: 'Awaiting return',
                      value: '$awaitingReturn $unit',
                    ),
                    _InventoryQuantityCard(
                      label: 'Held for inspection',
                      value: '$quarantined $unit',
                    ),
                    _InventoryQuantityCard(
                      label: 'Available to sell',
                      value: '${_inventoryAvailable(item)} $unit',
                    ),
                    _InventoryQuantityCard(
                      label: 'Total school stock',
                      value: '$total $unit',
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Held for inspection means returned, damaged or questionable stock that cannot be sold until checked. Expected physical stock is central store plus stock confirmed with staff; reservations remain in that physical total until custody changes.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Item information',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 24,
                  runSpacing: 12,
                  children: [
                    _InventoryInfo(label: 'Unit', value: unit),
                    if (item['costPrice'] != null)
                      _InventoryInfo(
                        label: 'Latest purchase cost',
                        value: _money(item['costPrice']),
                      ),
                    _InventoryInfo(
                      label: 'Unit selling price',
                      value: _money(item['sellingPrice']),
                    ),
                    if (item['margin'] != null)
                      _InventoryInfo(
                        label: 'Margin at latest cost',
                        value: _money(item['margin']),
                      ),
                    _InventoryInfo(
                      label: 'Low-stock alert',
                      value: '${item['lowStockThreshold'] ?? 0} $unit',
                    ),
                    _InventoryInfo(
                      label: 'Pending adjustments',
                      value:
                          '${pending.where((row) => row['status'] == 'PENDING_APPROVAL').length}',
                    ),
                  ],
                ),
                if (costBatches.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const Text(
                    'Stock cost batches',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Each receipt retains its own unit cost. Available quantities are allocated oldest first.',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      key: ValueKey('shop-cost-batches-${item['id']}'),
                      columnSpacing: 14,
                      columns: const [
                        DataColumn(label: Text('Received')),
                        DataColumn(label: Text('Unit cost'), numeric: true),
                        DataColumn(label: Text('Central'), numeric: true),
                        DataColumn(label: Text('Sellers'), numeric: true),
                        DataColumn(label: Text('Quarantine'), numeric: true),
                        DataColumn(label: Text('Value'), numeric: true),
                      ],
                      rows: costBatches.map((batch) {
                        final id = '${batch['batchId']}';
                        final received = id.startsWith('OPENING-')
                            ? 'Opening balance'
                            : id.startsWith('HISTORICAL-')
                            ? 'Previous sale return'
                            : id.startsWith('ADJUSTMENT-')
                            ? 'Adjustment'
                            : _dateLabel(batch['receivedAt']);
                        return DataRow(
                          cells: [
                            DataCell(Text(received)),
                            DataCell(Text(_money(batch['unitCost']))),
                            DataCell(Text('${batch['centralQuantity'] ?? 0}')),
                            DataCell(Text('${batch['sellerQuantity'] ?? 0}')),
                            DataCell(
                              Text('${batch['quarantineQuantity'] ?? 0}'),
                            ),
                            DataCell(Text(_money(batch['costValue']))),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ],
                if (held > 0) ...[
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    key: ValueKey('shop-item-holders-${item['id']}'),
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      _showInventoryHolders(item);
                    },
                    icon: const Icon(Icons.people_outline),
                    label: const Text('View stock holders'),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (_buyer)
            TextButton(
              key: ValueKey('shop-change-selling-price-${item['id']}'),
              onPressed: () {
                Navigator.pop(dialogContext);
                _dialog(_SellingPriceDialog(api: widget.api, item: item));
              },
              child: const Text('Change selling price'),
            ),
          if (_context?['canAdjustInventory'] == true)
            TextButton(
              key: ValueKey('shop-request-adjustment-${item['id']}'),
              onPressed: _hasPendingInventoryAdjustment(item)
                  ? null
                  : () {
                      Navigator.pop(dialogContext);
                      _dialog(
                        _InventoryAdjustmentDialog(
                          api: widget.api,
                          item: item,
                          contextData: _context!,
                        ),
                      );
                    },
              child: Text(
                _hasPendingInventoryAdjustment(item)
                    ? 'Adjustment awaiting approval'
                    : 'Request adjustment',
              ),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );

  Widget _inventoryAdjustmentsPanel() => _Panel(
    title: 'Adjustment requests',
    subtitle:
        'Requested corrections and write-offs. Stock changes only after approval.',
    child: _inventoryAdjustments.isEmpty
        ? const _Empty('No inventory adjustment requests have been recorded.')
        : _ModernShopTable<ShopJson>(
            tableKey: 'shop-inventory-adjustments-table',
            rows: _inventoryAdjustments,
            initialSortColumn: 0,
            initialSortAscending: false,
            rowKey: (row) => 'shop-inventory-adjustment-${row['id']}',
            columns: [
              _ShopTableColumn(
                label: 'Requested',
                sortValue: (row) => _shopDate(row['submittedAt']),
                cell: (row) => Text(_dateLabel(row['submittedAt'])),
              ),
              _ShopTableColumn(
                label: 'Item',
                sortValue: (row) => row['itemName'],
                cell: (row) => Text('${row['itemName']}'),
              ),
              _ShopTableColumn(
                label: 'Change',
                sortValue: (row) => row['change'],
                cell: (row) => Text(
                  '${row['currentQuantity']} → ${row['proposedQuantity']} ${row['unitOfMeasure']}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              _ShopTableColumn(
                label: 'Reason',
                sortValue: (row) => row['reason'],
                cell: (row) => Text('${row['reason']}'),
              ),
              _ShopTableColumn(
                label: 'Requester',
                sortValue: (row) => row['requesterName'],
                cell: (row) => Text('${row['requesterName']}'),
              ),
              _ShopTableColumn(
                label: 'Approver',
                sortValue: (row) => row['approverName'],
                cell: (row) => Text('${row['approverName']}'),
              ),
              _ShopTableColumn(
                label: 'Status',
                sortValue: (row) => row['status'],
                cell: (row) => Text(_status(row['status'])),
              ),
            ],
          ),
  );

  Future<void> _showInventoryHolders(ShopJson item) => showDialog<void>(
    context: context,
    builder: (_) {
      final holders = _maps(item['holders']);
      return AlertDialog(
        title: Text('Who holds ${item['displayName']}?'),
        content: SizedBox(
          width: 650,
          child: holders.isEmpty
              ? const _Empty('No stock is currently held by staff.')
              : _ModernShopTable<ShopJson>(
                  tableKey: 'shop-item-holder-breakdown',
                  rows: holders,
                  rowKey: (row) => 'shop-item-holder-${row['consignmentId']}',
                  columns: [
                    _ShopTableColumn(
                      label: 'Stock holder',
                      sortValue: (row) => row['holderName'],
                      cell: (row) => Text('${row['holderName']}'),
                    ),
                    _ShopTableColumn(
                      label: 'Location',
                      sortValue: (row) => row['locationName'] ?? '',
                      cell: (row) =>
                          Text('${row['locationName'] ?? 'Not specified'}'),
                    ),
                    _ShopTableColumn(
                      label: 'Status',
                      sortValue: (row) => row['status'],
                      cell: (row) => Text(_status(row['status'])),
                    ),
                    _ShopTableColumn(
                      label: 'On hand',
                      numeric: true,
                      sortValue: (row) => row['quantity'],
                      cell: (row) => Text('${row['quantity']}'),
                    ),
                    _ShopTableColumn(
                      label: 'Customer reserved',
                      numeric: true,
                      sortValue: (row) => row['reservedQuantity'],
                      cell: (row) => Text('${row['reservedQuantity']}'),
                    ),
                    _ShopTableColumn(
                      label: 'Awaiting return',
                      numeric: true,
                      sortValue: (row) => row['returnReservedQuantity'] ?? 0,
                      cell: (row) =>
                          Text('${row['returnReservedQuantity'] ?? 0}'),
                    ),
                    _ShopTableColumn(
                      label: 'Available',
                      numeric: true,
                      sortValue: (row) => row['availableQuantity'],
                      cell: (row) => Text('${row['availableQuantity']}'),
                    ),
                  ],
                ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );

  Future<void> _showPurchaseDetails(ShopJson purchase) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Stock receipt details'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${purchase['sourceTypeLabel'] ?? _stockSourceLabel(purchase['sourceType'])}${_stockSourceName(purchase) == null ? '' : ' · ${_stockSourceName(purchase)}'} · ${_dateOnly(purchase['receivedDate'] ?? purchase['purchaseDate'])}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Recorded by ${purchase['recordedByName'] ?? purchase['buyerName']}',
              ),
              if ('${purchase['sourceReference'] ?? ''}'.trim().isNotEmpty)
                Text(
                  displayPublicIds('Reference: ${purchase['sourceReference']}'),
                ),
              const SizedBox(height: 14),
              _ModernShopTable<ShopJson>(
                tableKey: 'shop-purchase-lines-${purchase['id']}',
                rows: _maps(purchase['lines']),
                columns: [
                  _ShopTableColumn(
                    label: 'Item',
                    sortValue: (line) => line['itemName'],
                    cell: (line) => Text('${line['itemName']}'),
                  ),
                  _ShopTableColumn(
                    label: 'Quantity',
                    numeric: true,
                    sortValue: (line) => line['quantity'],
                    cell: (line) => Text('${line['quantity']}'),
                  ),
                  _ShopTableColumn(
                    label: 'Unit cost',
                    numeric: true,
                    sortValue: (line) => line['unitCost'],
                    cell: (line) => Text(_money(line['unitCost'])),
                  ),
                  _ShopTableColumn(
                    label: 'Line total',
                    numeric: true,
                    sortValue: (line) => line['lineTotal'],
                    cell: (line) => Text(_money(line['lineTotal'])),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Total stock value: ${_money(purchase['totalValue'] ?? purchase['totalCost'])}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              if ('${purchase['notes'] ?? ''}'.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Notes: ${purchase['notes']}'),
              ],
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Widget _consignmentList() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_managerWorkspace && _buyer)
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: () => _dialog(
              _ConsignmentDialog(
                api: widget.api,
                contextData: _context!,
                items: _activeItems,
                roles: _roles,
              ),
            ),
            icon: const Icon(Icons.send_outlined),
            label: const Text('Prepare handover'),
          ),
        ),
      const SizedBox(height: 12),
      _Panel(
        title: _sellerWorkspace
            ? 'Stock assigned to me'
            : 'Stock handovers and custody',
        subtitle: _sellerWorkspace
            ? 'Confirm receipt or report a problem for pending handovers. Use the stock actions menu to return items.'
            : 'Preparing a handover reserves central stock. Custody changes only after the recipient physically counts and confirms it.',
        child: _scopedConsignments.isEmpty
            ? _Empty(
                _sellerScopeId == null
                    ? 'No stock has been issued.'
                    : 'No stock handovers were found for this seller.',
              )
            : _ModernShopTable<ShopJson>(
                tableKey: 'shop-stock-custody-table',
                rows: _scopedConsignments,
                showHorizontalScrollbar: true,
                initialSortColumn: _sellerWorkspace ? 1 : 0,
                pinFirst: _sellerWorkspace
                    ? (row) => row['status'] == 'PENDING_ACCEPTANCE'
                    : null,
                rowKey: (row) => 'shop-consignment-${row['id']}',
                columns: [
                  if (_sellerWorkspace)
                    _ShopTableColumn(label: 'Actions', cell: _handoverActions),
                  if (!_sellerWorkspace)
                    _ShopTableColumn(
                      label: 'Stock holder',
                      sortValue: (row) => row['sellerName'],
                      cell: (row) => Text('${row['sellerName']}'),
                    ),
                  _ShopTableColumn(
                    label: 'Item',
                    sortValue: (row) => row['itemName'],
                    cell: (row) => Text('${row['itemName']}'),
                  ),
                  _ShopTableColumn(
                    label: 'Status',
                    sortValue: (row) => row['status'],
                    cell: _handoverStatus,
                  ),
                  if (_sellerWorkspace)
                    _ShopTableColumn(
                      label: 'Stock holder',
                      sortValue: (row) => row['sellerName'],
                      cell: (row) => Text('${row['sellerName']}'),
                    ),
                  _ShopTableColumn(
                    label: 'Assigned',
                    numeric: true,
                    sortValue: (row) => row['assignedQuantity'],
                    cell: (row) => Text('${row['assignedQuantity']}'),
                  ),
                  _ShopTableColumn(
                    label: 'Sold',
                    numeric: true,
                    sortValue: (row) => row['soldQuantity'],
                    cell: (row) => Text('${row['soldQuantity']}'),
                  ),
                  _ShopTableColumn(
                    label: 'Reserved',
                    numeric: true,
                    sortValue: (row) => row['reservedQuantity'] ?? 0,
                    cell: (row) => Text('${row['reservedQuantity'] ?? 0}'),
                  ),
                  _ShopTableColumn(
                    label: 'Available',
                    numeric: true,
                    sortValue: (row) =>
                        row['availableQuantity'] ?? row['remainingQuantity'],
                    cell: (row) => Text(
                      '${row['availableQuantity'] ?? row['remainingQuantity']}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (!_sellerWorkspace)
                    _ShopTableColumn(label: 'Actions', cell: _handoverActions),
                ],
              ),
      ),
    ],
  );

  bool _hasPendingStaffReturn(ShopJson consignment) => _staffReturns.any(
    (row) =>
        row['consignmentId'] == consignment['id'] &&
        row['status'] == 'PENDING_RECEIPT',
  );

  Widget _handoverStatus(ShopJson row) {
    if (_sellerWorkspace && row['status'] == 'PENDING_ACCEPTANCE') {
      return const Text('Awaiting your receipt');
    }
    if (_sellerWorkspace &&
        const {'ACTIVE', 'SOLD_OUT', 'CLOSED'}.contains(row['status'])) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_status(row['status'])),
          const Text(
            'Receipt confirmed',
            style: TextStyle(color: AppColors.green, fontSize: 12),
          ),
        ],
      );
    }
    return Text(_status(row['status']));
  }

  Widget _receiptRowActions({
    required Key problemKey,
    required Key confirmKey,
    required VoidCallback? onProblem,
    required VoidCallback? onConfirm,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      OutlinedButton(
        key: problemKey,
        onPressed: onProblem,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.red,
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        child: const Text('Problem'),
      ),
      const SizedBox(width: 8),
      FilledButton(
        key: confirmKey,
        onPressed: onConfirm,
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        child: const Text('Confirm receipt'),
      ),
    ],
  );

  Widget _handoverActions(ShopJson row) {
    final isRecipient =
        _sellerWorkspace &&
        (row['holderId'] ?? row['sellerId']) == _currentUserId;
    if (isRecipient && row['status'] == 'PENDING_ACCEPTANCE') {
      return _receiptRowActions(
        problemKey: ValueKey('shop-handover-problem-${row['id']}'),
        confirmKey: ValueKey('shop-handover-confirm-${row['id']}'),
        onProblem: _answeringStockIssue || _reconciliationLocked
            ? null
            : () => _answerIssue(row, false),
        onConfirm: _answeringStockIssue || _reconciliationLocked
            ? null
            : () => _answerIssue(row, true),
      );
    }
    if (_hasPendingStaffReturn(row)) {
      return const Text('Awaiting store receipt');
    }
    if (isRecipient &&
        row['status'] == 'ACTIVE' &&
        ((row['availableQuantity'] ?? 0) as num).toInt() > 0) {
      return PopupMenuButton<String>(
        key: ValueKey('shop-stock-actions-${row['id']}'),
        tooltip: 'Stock actions',
        enabled: !_reconciliationLocked,
        icon: const Icon(Icons.more_horiz),
        onSelected: (_) =>
            _dialog(_ReturnDialog(api: widget.api, consignment: row)),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'return', child: Text('Return items')),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  Future<void> _answerIssue(ShopJson row, bool accept) async {
    if (_answeringStockIssue) return;
    setState(() => _answeringStockIssue = true);
    try {
      String? reason;
      int? receivedQuantity;
      if (accept) {
        receivedQuantity = await showDialog<int>(
          context: context,
          builder: (_) => StockReceiptConfirmationDialog(
            description:
                '${row['assignedQuantity']} ${row['unitOfMeasure'] ?? 'items'} · ${row['itemName']}',
            expectedQuantity: (row['assignedQuantity'] as num).toInt(),
            confirmKey: const ValueKey('confirm-stock-received'),
          ),
        );
        if (receivedQuantity == null || !mounted) return;
      } else {
        reason = await _showShopReasonDialog(
          context,
          title: 'Report a stock problem',
          label: 'What is wrong?',
          hint: 'Wrong item or quantity',
          submitText: 'Report problem',
          maxLength: 500,
        );
        if (reason == null || !mounted) return;
      }
      await widget.api.answerStockIssue(
        row,
        accept ? 'ACCEPT' : 'REJECT',
        reason: reason,
        receivedQuantity: receivedQuantity,
        itemsInRecipientPossession: accept ? true : null,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              accept
                  ? 'Receipt confirmed. The stock is now available.'
                  : 'Problem reported. The stock returned to the central store.',
            ),
          ),
        );
      }
      if (mounted) await _load();
    } catch (e) {
      if (mounted && e is ShopApiException && e.statusCode == 409) {
        await _load();
      }
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _answeringStockIssue = false);
    }
  }

  Future<void> _openSaleDialog({required bool collectFromStore}) async {
    if (_shopDialogOpen) return;
    _shopDialogOpen = true;
    final workspace = _workspace;
    final page = _page;
    try {
      final stock = await widget.api.availableCustody();
      if (!mounted || workspace != _workspace || page != _page) return;
      setState(() => _availableCustody = stock);
      final choices = collectFromStore
          ? _collectionChoices
          : _collectionChoices
                .where(
                  (row) =>
                      (row['holderId'] ?? row['sellerId']) == _currentUserId &&
                      row['status'] == 'ACTIVE' &&
                      (row['availableQuantity'] as num? ?? 0) > 0,
                )
                .toList();
      if (choices.isEmpty) {
        _errorSnack(context, 'No confirmed stock is available to sell.');
        return;
      }
      final itemCodes = {for (final item in _items) item['id']: item['sku']};
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _SaleDialog(
          api: widget.api,
          choices: [
            for (final choice in choices)
              {...choice, 'sku': choice['sku'] ?? itemCodes[choice['itemId']]},
          ],
          contextData: _context!,
          collectFromStore: collectFromStore,
        ),
      );
      if (changed == true && mounted) await _load();
    } catch (error) {
      if (mounted) _errorSnack(context, error);
    } finally {
      _shopDialogOpen = false;
    }
  }

  Widget _sellerSaleActions() {
    final stock = _consignments
        .where(
          (c) =>
              (c['holderId'] ?? c['sellerId']) == _currentUserId &&
              c['status'] == 'ACTIVE' &&
              ((c['availableQuantity'] ?? 0) as num).toInt() > 0,
        )
        .toList();
    return _Panel(
      title: 'New sale',
      subtitle:
          'Sell your confirmed stock for immediate handover or later collection.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                key: const ValueKey('shop-sell-immediate'),
                onPressed:
                    _loading ||
                        _reconciliationLocked ||
                        !_seller ||
                        stock.isEmpty
                    ? null
                    : () => _openSaleDialog(collectFromStore: false),
                icon: const Icon(Icons.done_all),
                label: const Text('Sell and hand over now'),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey('shop-sell-collection'),
                onPressed:
                    _loading ||
                        _reconciliationLocked ||
                        !_seller ||
                        _collectionChoices.isEmpty
                    ? null
                    : () => _openSaleDialog(collectFromStore: true),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Sell for later collection'),
              ),
            ],
          ),
          if (_reconciliationLocked ||
              !_seller ||
              (stock.isEmpty && _collectionChoices.isEmpty)) ...[
            const SizedBox(height: 10),
            Text(
              _reconciliationLocked
                  ? 'Complete the reconciliation before making sales.'
                  : !_seller
                  ? 'Enable Seller payment access in Shop Office before making sales.'
                  : 'You need confirmed stock in your custody before making a sale.',
              style: const TextStyle(color: AppColors.muted),
            ),
          ],
        ],
      ),
    );
  }

  List<ShopJson> get _releasedGoodsRows => [
    for (final receipt in _releasedReceipts)
      {
        'id': "receipt-${receipt['id']}",
        'reference': receipt['reference'],
        'buyer': _receiptBuyer(receipt),
        'lines': receipt['sale']?['lines'],
        'sale': receipt['sale'],
        'releasedAt': receipt['redeemedAt'] ?? receipt['issuedAt'],
        'releasedBy': receipt['redeemedByName'],
        'cashier': receipt['cashierName'],
        'amount':
            receipt['collectionAmount'] ?? receipt['sale']?['totalAmount'],
        'personalCollection': receipt['collectionAmount'] != null,
        'type': 'Sale',
      },
    for (final row in _customerReturns.where(
      (row) =>
          row['replacementHolderId'] == _currentUserId &&
          row['outcome'] == 'REPLACEMENT' &&
          row['replacementReleasedAt'] != null,
    ))
      {
        'id': "replacement-${row['id']}",
        'reference': row['receiptReference'],
        'buyer': row['buyerName'],
        'lines': row['lines'],
        'releasedAt': row['replacementReleasedAt'],
        'releasedBy': row['replacementReleasedByName'],
        'type': 'Replacement',
      },
  ];

  Widget _release() {
    final released = _releasedGoodsRows;
    return _Panel(
      title: 'Release goods',
      subtitle: released.length == 1
          ? '1 completed collection'
          : '${released.length} completed collections',
      action: !(_goods || _holder || _seller)
          ? null
          : FilledButton.icon(
              key: const ValueKey('shop-open-release-goods'),
              onPressed: _reconciliationLocked
                  ? null
                  : () => _dialog(
                      _ReleaseGoodsDialog(
                        api: widget.api,
                        canRelease: _canReleaseReceipt,
                        canRequestCancellation: _canRequestCancellation,
                        approvers: _maps(_context?['returnApprovers']),
                        replacements: _myPendingReplacements,
                      ),
                    ),
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Release goods'),
            ),
      child: released.isEmpty
          ? const _Empty('No goods released yet.')
          : _ModernShopTable<ShopJson>(
              tableKey: 'shop-released-goods-table',
              rows: released,
              showHorizontalScrollbar: true,
              initialSortColumn: 0,
              initialSortAscending: false,
              rowKey: (row) => "shop-released-${row['id']}",
              onRowTap: _showReleasedGoodsDetails,
              columns: [
                _ShopTableColumn(
                  label: 'Released',
                  sortValue: (row) => _dateValue(row['releasedAt']),
                  cell: (row) => Text(
                    '${_dateLabel(row['releasedAt'])} ${_timeLabel(row['releasedAt'])}'
                        .trim(),
                  ),
                ),
                _ShopTableColumn(
                  label: 'Receipt',
                  sortValue: (row) => row['reference'],
                  cell: (row) => Text(
                    '${row['reference']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                _ShopTableColumn(
                  label: 'Buyer',
                  sortValue: (row) => row['buyer'],
                  cell: (row) => Text('${row['buyer']}'),
                ),
                _ShopTableColumn(
                  label: 'Items',
                  sortValue: (row) => _collectionLineSummary(row['lines']),
                  cell: (row) => _CollectionItemsText(row['lines']),
                ),
                _ShopTableColumn(
                  label: 'Type',
                  sortValue: (row) => row['type'],
                  cell: (row) => Text('${row['type']}'),
                ),
                _ShopTableColumn(
                  label: 'Status',
                  sortValue: (row) => row['sale']?['status'],
                  cell: (row) => Text(
                    shopRefundStatusLabel(row['sale']?['status']) ??
                        'Collected',
                  ),
                ),
                _ShopTableColumn(
                  label: 'Actions',
                  cell: (row) => TextButton(
                    key: ValueKey("shop-released-details-${row['id']}"),
                    onPressed: () => _showReleasedGoodsDetails(row),
                    child: const Text('Details'),
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> _showReleasedGoodsDetails(ShopJson row) async {
    if (_shopDialogOpen) return;
    final sale = row['sale'] is Map
        ? Map<String, dynamic>.from(row['sale'] as Map)
        : null;
    final canReturn =
        sale != null &&
        const {'COLLECTED', 'PARTIALLY_REFUNDED'}.contains(sale['status']) &&
        _maps(
          sale['lines'],
        ).any((line) => (line['returnableQuantity'] as num? ?? 0) > 0);
    bool? startReturn;
    _shopDialogOpen = true;
    try {
      startReturn = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Released goods details'),
          scrollable: true,
          content: SizedBox(
            width: 480,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${row['buyer']}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text('${row['reference']} · ${row['type']}'),
                const Divider(height: 24),
                for (final line in groupShopReceiptLines(_maps(row['lines'])))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShopReviewText(
                          value: '${line['quantity']}',
                          suffix: ' × ${line['itemName']}',
                        ),
                        if (line['returnableQuantity'] != null)
                          Text(
                            "${line['returnableQuantity']} available to return",
                            style: const TextStyle(color: AppColors.muted),
                          ),
                      ],
                    ),
                  ),
                const Divider(height: 24),
                if (row['amount'] != null) ...[
                  ShopReviewSummary(
                    label: row['personalCollection'] == true
                        ? 'Items released'
                        : 'Receipt total',
                    value: _money(row['amount']),
                  ),
                  const SizedBox(height: 8),
                ],
                if (row['cashier'] != null) Text("Sold by ${row['cashier']}"),
                if (row['releasedBy'] != null)
                  Text("Released by ${row['releasedBy']}"),
                Text(
                  '${_dateLabel(row['releasedAt'])} ${_timeLabel(row['releasedAt'])}'
                      .trim(),
                ),
                const Text(
                  'Collected · Goods released',
                  style: TextStyle(
                    color: AppColors.green,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (shopRefundStatusLabel(sale?['status']) != null) ...[
                  Text(
                    shopRefundStatusLabel(sale?['status'])!,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text('Refunded to date: ${_money(sale?['refundedAmount'])}'),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Close'),
            ),
            if (canReturn)
              FilledButton(
                key: ValueKey("shop-start-return-${sale['id']}"),
                onPressed: _reconciliationLocked
                    ? null
                    : () => Navigator.pop(dialogContext, true),
                child: const Text('Start return'),
              ),
          ],
        ),
      );
    } finally {
      _shopDialogOpen = false;
    }
    if (startReturn == true && mounted && sale != null) {
      await _dialog(
        _CustomerReturnDialog(
          api: widget.api,
          sale: sale,
          approvers: _maps(_context?['returnApprovers']),
        ),
      );
    }
  }

  Widget _reconciliationPage() {
    if (_sellerWorkspace) return _accounts(personal: true);
    final personal =
        _activeReconciliationSection == _ReconciliationSection.personal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!personal && _shopManagement && widget.signOffClient != null)
          TermSignOffAction(
            key: ValueKey(_reconciliationRecords.map((row) => row['status']).join(',')),
            client: widget.signOffClient!,
            schoolId: widget.api.schoolId,
            area: SignOffArea.shop,
          ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<_ReconciliationSection>(
            key: const ValueKey('shop-reconciliation-sections'),
            segments: [
              if (_shopManagement)
                ButtonSegment(
                  value: _ReconciliationSection.staff,
                  icon: const Icon(Icons.groups_outlined),
                  label: Text(
                    _countLabel('Staff accounts', _pendingStaffReconciliations),
                  ),
                ),
              if (_canViewMyAccount)
                ButtonSegment(
                  value: _ReconciliationSection.personal,
                  icon: const Icon(Icons.person_outline),
                  label: Text(
                    _countLabel('My account', _personalPendingReconciliations),
                  ),
                ),
            ],
            selected: {_activeReconciliationSection},
            onSelectionChanged: (value) {
              setState(() => _reconciliationSection = value.first);
              unawaited(_refreshOnNavigation());
            },
          ),
        ),
        const SizedBox(height: 14),
        if (!personal && _canManageSellers) ...[
          _sellerScopeControl(),
          const SizedBox(height: 14),
        ],
        _accounts(personal: personal),
      ],
    );
  }

  Widget _accounts({required bool personal}) => ShopReconciliationScreen(
    key: ValueKey(
      'shop-${_workspace?.name}-reconciliation-$personal-$_pageVisit',
    ),
    api: widget.api,
    contextData: _context!,
    onChanged: _load,
    onRecordsLoaded: _applyReconciliationRecords,
    sellerFilterId: personal ? _currentUserId : _sellerScopeId,
    perspective: personal
        ? ShopReconciliationPerspective.seller
        : ShopReconciliationPerspective.manager,
  );

  Widget _cashRemittances({bool personal = false}) => ShopReconciliationScreen(
    key: ValueKey('shop-${_workspace?.name}-remittances-$personal-$_pageVisit'),
    api: widget.api,
    contextData: _context!,
    onChanged: _load,
    onRecordsLoaded: (records) {
      if (mounted) setState(() => _remittanceRecords = records);
    },
    view: ShopReconciliationView.remittances,
    sellerFilterId: personal ? _currentUserId : _activityScopeId,
    perspective: personal || _personalWorkspace
        ? ShopReconciliationPerspective.seller
        : ShopReconciliationPerspective.manager,
  );

  ({String from, String to}) _period(int? days, DateTimeRange? dates) {
    final now = DateTime.now();
    final from = dates != null
        ? _ymd(dates.start)
        : days == null
        ? '1000-01-01'
        : _ymd(now.subtract(Duration(days: days == 0 ? 0 : days - 1)));
    return (from: from, to: _ymd(dates?.end ?? now));
  }

  ({String from, String to}) get _salesPeriod => _period(_salesDays, _salesDates);
  ({String from, String to}) get _performancePeriod => _period(_performanceDays, _performanceDates);
  Future<List<ShopJson>> _salesFor(({String from, String to}) period) =>
      widget.api.sales(from: period.from, to: period.to);

  bool get _performance => _salesSection == _SalesSection.performance;
  int? get _selectedSalesDays => _performance ? _performanceDays : _salesDays;
  DateTimeRange? get _selectedDates => _performance ? _performanceDates : _salesDates;

  Future<void> _chooseSaleDates() async {
    final dates = await showHistoryDateRange(context, initialRange: _selectedDates);
    if (mounted && dates != null) await _changeSalesRange(null, dates: dates);
  }

  Future<void> _changeSalesRange(int? days, {DateTimeRange? dates}) async {
    final performance = _performance;
    final revision = ++_dataRevision;
    setState(() => _loading = true);
    try {
      final rows = await _salesFor(_period(days, dates));
      if (!mounted || revision != _dataRevision) return;
      setState(() {
        if (performance) {
          _performanceDays = days;
          _performanceDates = dates;
          _performanceSales = rows;
        } else {
          _salesDays = days;
          _salesDates = dates;
          _sales = rows;
        }
      });
    } catch (e) {
      if (mounted && revision == _dataRevision) _errorSnack(context, e);
    } finally {
      if (mounted && revision == _dataRevision) {
        setState(() => _loading = false);
      }
    }
  }

  List<ShopJson> _matchingItems(ShopJson sale) => _maps(sale['lines'])
      .where((line) => '${line['itemName']}'.toLowerCase().contains(_saleItemQuery))
      .toList();

  Widget _matchingItemDetails(ShopJson sale) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final line in _matchingItems(sale))
        Text('${line['itemName']} · ${line['quantity']} × ${_money(line['unitPrice'])} · ${_money(line['lineTotal'])}'),
    ],
  );

  List<ShopJson> get _itemPerformance {
    final rows = <int, ShopJson>{};
    for (final item in _items.where(
      (i) => i['active'] == true && !_sellerWorkspace,
    )) {
      rows[item['id'] as int] = {
        'name': item['displayName'],
        'category': item['category'],
        'quantity': 0,
        'revenue': 0.0,
        'margin': 0.0,
        'available': item['availableQuantity'],
      };
    }
    for (final sale in _scopeSales(
      _performanceSales,
    ).where((s) => s['status'] != 'CANCELLED')) {
      for (final line in _maps(sale['lines'])) {
        final item = _items.cast<ShopJson?>().firstWhere(
          (i) => i?['id'] == line['itemId'],
          orElse: () => null,
        );
        final row = rows.putIfAbsent(
          line['itemId'] as int,
          () => {
            'name': line['itemName'],
            'category': item?['category'] ?? 'Other',
            'quantity': 0,
            'revenue': 0.0,
            'margin': 0.0,
            'available': 0,
          },
        );
        final quantity = ((line['netQuantity'] ?? line['quantity']) as num)
            .toInt();
        row['quantity'] = (row['quantity'] as int) + quantity;
        row['revenue'] =
            (row['revenue'] as double) +
            ((line['netRevenue'] ?? line['lineTotal']) as num).toDouble();
        if (row['margin'] == null) continue;
        if (line['netProfit'] is num) {
          row['margin'] =
              (row['margin'] as double) + (line['netProfit'] as num).toDouble();
        } else if (line['costTotal'] is num && line['netQuantity'] == null) {
          row['margin'] =
              (row['margin'] as double) +
              ((line['lineTotal'] as num).toDouble() -
                  (line['costTotal'] as num).toDouble());
        } else if (_maps(sale['lines']).length == 1 && sale['profit'] is num) {
          row['margin'] =
              (row['margin'] as double) + (sale['profit'] as num).toDouble();
        } else {
          row['margin'] = null;
        }
      }
    }
    final result = rows.values.where((row) =>
        '${row['name']}'.toLowerCase().contains(_saleItemQuery)).toList();
    result.sort(
      (a, b) => (b['quantity'] as int).compareTo(a['quantity'] as int),
    );
    return result;
  }

  Widget _salesPage() {
    final matches = _saleItemQuery.isEmpty ? _scopedSales :
        _scopedSales.where((sale) => _matchingItems(sale).isNotEmpty).toList();
    num scopedTotal(String method) => _scopedSales
        .where(
          (sale) =>
              sale['status'] != 'CANCELLED' && sale['paymentMethod'] == method,
        )
        .fold<num>(
          0,
          (sum, sale) =>
              sum +
              ((sale['netAmount'] as num?) ??
                  (sale['totalAmount'] as num?) ??
                  0),
        );
    Object? cashSalesTotal;
    Object? momoSalesTotal;
    if (!_personalWorkspace && _activityScopeId == null && _salesDays == 30) {
      cashSalesTotal = _dashboard?['cashSales'];
      momoSalesTotal = _dashboard?['momoSales'];
    } else {
      cashSalesTotal = scopedTotal('CASH');
      momoSalesTotal = scopedTotal('MOMO');
    }
    final saleIds = _scopedSales
        .map((sale) => sale['id'])
        .whereType<num>()
        .toSet();
    final saleReferences = _scopedSales
        .map(_saleReceiptReference)
        .whereType<String>()
        .toSet();
    final pendingOutsidePeriod = _personalWorkspace && _currentUserId == null
        ? <ShopJson>[]
        : _receipts
              .where(
                (receipt) =>
                    (_activityScopeId == null ||
                        (receipt['cashierId'] ??
                                receipt['sale']?['processedBy']) ==
                            _activityScopeId) &&
                    _awaitingCollection(receipt) &&
                    !saleIds.contains(receipt['sale']?['id']) &&
                    !saleReferences.contains(receipt['reference']),
              )
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_managerWorkspace && _canCollectPayment) ...[
          FilledButton.icon(
            key: const ValueKey('shop-receive-payment'),
            onPressed:
                _loading || _reconciliationLocked || _collectionChoices.isEmpty
                ? null
                : () => _openSaleDialog(collectFromStore: true),
            icon: const Icon(Icons.payments_outlined),
            label: const Text('Receive payment'),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 18),
            child: Text(
              _reconciliationLocked
                  ? 'Complete the reconciliation before receiving payments.'
                  : _collectionChoices.isEmpty
                  ? 'No confirmed store stock is available to sell.'
                  : 'Receive payment and issue a receipt for collection from the store.',
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
        ],
        SegmentedButton<_SalesSection>(
          segments: const [
            ButtonSegment(
              value: _SalesSection.history,
              icon: Icon(Icons.receipt_long_outlined),
              label: Text('History'),
            ),
            ButtonSegment(
              value: _SalesSection.performance,
              icon: Icon(Icons.bar_chart_outlined),
              label: Text('Performance'),
            ),
          ],
          selected: {_salesSection},
          onSelectionChanged: (value) {
            setState(() => _salesSection = value.first);
            unawaited(_refreshOnNavigation());
          },
        ),
        const SizedBox(height: 14),
        if (_salesSection == _SalesSection.history) ...[
          if (_sellerWorkspace &&
              (_seller ||
                  (_shopManagement &&
                      _context?['canReceiveStock'] != true))) ...[
            _sellerSaleActions(),
            const SizedBox(height: 14),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _Metric(
                'Cash sales total',
                _money(cashSalesTotal),
                Icons.payments_outlined,
                AppColors.green,
              ),
              _Metric(
                'MoMo sales total',
                _money(momoSalesTotal),
                Icons.phone_android_outlined,
                AppColors.blue,
              ),
              if (_managerWorkspace && (_admin || _buyer))
                _Metric(
                  'Stock value',
                  _money(_dashboard?['stockValue']),
                  Icons.inventory_outlined,
                  AppColors.amber,
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Today'),
                selected: _selectedSalesDays == 0,
                onSelected: (_) => _changeSalesRange(0),
              ),
              ChoiceChip(
                label: const Text('Last 7 days'),
                selected: _selectedSalesDays == 7,
                onSelected: (_) => _changeSalesRange(7),
              ),
              ChoiceChip(
                label: const Text('Last 30 days'),
                selected: _selectedSalesDays == 30,
                onSelected: (_) => _changeSalesRange(30),
              ),
              ChoiceChip(
                label: const Text('All time'),
                selected: _selectedSalesDays == null && _selectedDates == null,
                onSelected: (_) => _changeSalesRange(null),
              ),
              ChoiceChip(
                label: Text(_selectedDates == null ? 'Date range' :
                    '${_dateLabel(_selectedDates!.start)} to ${_dateLabel(_selectedDates!.end)}'),
                selected: _selectedDates != null,
                onSelected: (_) => _chooseSaleDates(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: 380,
          child: TextField(
            key: const ValueKey('shop-sales-item-search'),
            controller: _saleItemSearch,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search by item name',
              isDense: true,
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_salesSection == _SalesSection.history) ...[
          _Panel(
            title: 'Sales history',
            subtitle: _saleItemQuery.isEmpty
                ? 'Immediate handovers and store collections share one financial record.'
                : '${matches.length} matching sales · Item amounts are shown before refunds.',
            child: matches.isEmpty
                ? const _Empty('No matching sales for this period.')
                : _ModernShopTable<ShopJson>(
                    tableKey: 'shop-sales-table',
                    rows: matches,
                    initialSortColumn: 0,
                    initialSortAscending: false,
                    rowKey: (row) => 'shop-sale-${row['id']}',
                    columns: [
                      _ShopTableColumn(
                        label: 'Date',
                        sortValue: (row) => _dateValue(row['createdAt']),
                        cell: (row) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _dateLabel(row['createdAt']),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              _timeLabel(row['createdAt']),
                              style: const TextStyle(
                                color: AppColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _ShopTableColumn(
                        label: 'Receipt',
                        sortValue: (row) => _saleReceiptReference(row),
                        cell: (row) => TextButton(
                          key: ValueKey('shop-view-sale-receipt-${row['id']}'),
                          onPressed: _saleReceiptReference(row) == null
                              ? null
                              : () => _viewSaleReceipt(row),
                          child: Text(
                            _saleReceiptReference(row) ?? 'Not available',
                          ),
                        ),
                      ),
                      if (_saleItemQuery.isNotEmpty)
                        _ShopTableColumn(
                          label: 'Matching items',
                          cell: _matchingItemDetails,
                        ),
                      _ShopTableColumn(
                        label: 'Buyer',
                        sortValue: (row) =>
                            row['buyerName'] ?? row['studentName'] ?? 'Buyer',
                        cell: (row) => Text(
                          '${row['buyerName'] ?? row['studentName'] ?? 'Buyer'}',
                        ),
                      ),
                      _ShopTableColumn(
                        label: 'Collection',
                        sortValue: (row) => row['modelType'],
                        cell: (row) => Text(
                          row['modelType'] == 'IMMEDIATE_RELEASE' ||
                                  row['modelType'] == 'CONSIGNMENT'
                              ? 'Given immediately'
                              : 'Store collection',
                        ),
                      ),
                      _ShopTableColumn(
                        label: 'Processed by',
                        sortValue: (row) => row['processedByName'],
                        cell: (row) => Text('${row['processedByName']}'),
                      ),
                      _ShopTableColumn(
                        label: 'Payment',
                        sortValue: (row) => row['paymentMethod'],
                        cell: (row) => Text(_status(row['paymentMethod'])),
                      ),
                      _ShopTableColumn(
                        label: 'Status',
                        sortValue: (row) => row['status'],
                        cell: (row) => Text(
                          _awaitingCollection(row) &&
                                  _maps(
                                    row['lines'],
                                  ).any((line) => line['releasedAt'] != null)
                              ? 'Partially collected'
                              : _status(row['status']),
                        ),
                      ),
                      _ShopTableColumn(
                        label: 'Sale total',
                        numeric: true,
                        sortValue: (row) => row['totalAmount'],
                        cell: (row) => Text(_money(row['totalAmount'])),
                      ),
                      if (_managerWorkspace && (_admin || _buyer))
                        _ShopTableColumn(
                          label: 'Sale profit',
                          numeric: true,
                          sortValue: (row) => row['profit'],
                          cell: (row) => Text(_money(row['profit'])),
                        ),
                      _ShopTableColumn(
                        label: 'Actions',
                        cell: (row) => TextButton(
                          key: ValueKey('shop-open-sale-${row['id']}'),
                          onPressed: () => _showSaleDetails(row),
                          child: const Text('Details'),
                        ),
                      ),
                    ],
                  ),
          ),
          if (_saleItemQuery.isEmpty && pendingOutsidePeriod.isNotEmpty) ...[
            const SizedBox(height: 14),
            _Panel(
              title: 'Pending collections outside this period',
              subtitle:
                  'Open an outstanding receipt to view its collection details.',
              child: _issuedReceiptsTable(
                emptyMessage: 'No outstanding receipts outside this period.',
                tableKey: 'shop-pending-outside-period',
                selectedReceipts: pendingOutsidePeriod,
              ),
            ),
          ],
        ] else
          _Panel(
            title: _sellerWorkspace
                ? 'My item performance'
                : 'Item performance',
            subtitle:
                'Net units and revenue for sales in the selected period, including approved returns and paid refunds.',
            child: _items.isEmpty
                ? const _Empty('Add catalogue items to see item performance.')
                : _ModernShopTable<ShopJson>(
                    tableKey: 'shop-item-performance-table',
                    rows: _itemPerformance,
                    initialSortColumn: 2,
                    initialSortAscending: false,
                    rowKey: (row) =>
                        'shop-performance-${row['id'] ?? row['name']}',
                    columns: [
                      _ShopTableColumn(
                        label: 'Item',
                        sortValue: (row) => row['name'],
                        cell: (row) => Text('${row['name']}'),
                      ),
                      _ShopTableColumn(
                        label: 'Category',
                        sortValue: (row) => row['category'],
                        cell: (row) => Text('${row['category']}'),
                      ),
                      _ShopTableColumn(
                        label: 'Net units',
                        numeric: true,
                        sortValue: (row) => row['quantity'],
                        cell: (row) => Text('${row['quantity']}'),
                      ),
                      _ShopTableColumn(
                        label: 'Net revenue',
                        numeric: true,
                        sortValue: (row) => row['revenue'],
                        cell: (row) => Text(_money(row['revenue'])),
                      ),
                      if (_managerWorkspace && (_admin || _buyer))
                        _ShopTableColumn(
                          label: 'Gross margin total',
                          numeric: true,
                          sortValue: (row) => row['margin'],
                          cell: (row) => Text(
                            row['margin'] == null ? '—' : _money(row['margin']),
                          ),
                        ),
                      if (_managerWorkspace && _shopManagement)
                        _ShopTableColumn(
                          label: 'Available',
                          numeric: true,
                          sortValue: (row) => row['available'],
                          cell: (row) => Text('${row['available']}'),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }

  Future<void> _loadReport() async {
    final revision = ++_reportRevision;
    setState(() => _reportLoading = true);
    try {
      final report = await widget.api.reportSummary(
        from: _ymd(_reportFrom),
        to: _ymd(_reportTo),
      );
      if (mounted && revision == _reportRevision) {
        setState(() => _report = report);
      }
    } catch (error) {
      if (mounted && revision == _reportRevision) _errorSnack(context, error);
    } finally {
      if (mounted && revision == _reportRevision) {
        setState(() => _reportLoading = false);
      }
    }
  }

  Future<void> _changeReportRange(int? days) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (days == -2) {
      final termFrom = _shopDate(_report?['termFrom']);
      final configuredTermTo = _shopDate(_report?['termTo']);
      if (termFrom == null || configuredTermTo == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Active term dates are not available yet.'),
            ),
          );
        }
        return;
      }
      final termTo = configuredTermTo.isAfter(today) ? today : configuredTermTo;
      if (termFrom.isAfter(termTo)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('This term has not started yet.')),
          );
        }
        return;
      }
      setState(() {
        _reportDays = -2;
        _reportFrom = termFrom;
        _reportTo = termTo;
      });
      await _loadReport();
      return;
    }
    setState(() {
      _reportDays = days;
      _reportTo = today;
      _reportFrom = days == null
          ? DateTime(now.year, 1, 1)
          : _reportTo.subtract(Duration(days: days == 0 ? 0 : days - 1));
    });
    await _loadReport();
  }

  Future<void> _pickReportRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(DateTime.now().year - 10),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _reportFrom, end: _reportTo),
      helpText: 'Choose report period',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _reportDays = -1;
      _reportFrom = picked.start;
      _reportTo = picked.end;
    });
    await _loadReport();
  }

  Future<void> _choosePdfReportSections() async {
    if (_shopDialogOpen || _report == null || _downloadingReport) return;
    _shopDialogOpen = true;
    final selected = {_reportView};
    final contentWidth = (MediaQuery.sizeOf(context).width - 128).clamp(
      180.0,
      680.0,
    );
    final columnWidth = contentWidth >= 570
        ? (contentWidth - 12) / 2
        : contentWidth;
    Set<String>? approved;
    try {
      approved = await showDialog<Set<String>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Generate PDF report'),
            scrollable: true,
            content: SizedBox(
              width: contentWidth,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${_dateLabel(_reportFrom)} to ${_dateLabel(_reportTo)}',
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${selected.length} ${selected.length == 1 ? 'section' : 'sections'} selected',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setDialogState(
                          () => selected.addAll(_shopReportTypes.keys),
                        ),
                        child: const Text('Select all'),
                      ),
                      TextButton(
                        onPressed: () => setDialogState(selected.clear),
                        child: const Text('Clear all'),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 12,
                    children: [
                      for (final entry in _shopReportTypes.entries)
                        SizedBox(
                          width: columnWidth,
                          child: CheckboxListTile(
                            key: ValueKey('shop-report-section-${entry.key}'),
                            title: Text(entry.value),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: selected.contains(entry.key),
                            onChanged: (value) => setDialogState(() {
                              if (value == true) {
                                selected.add(entry.key);
                              } else {
                                selected.remove(entry.key);
                              }
                            }),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                key: const ValueKey('shop-generate-pdf-report'),
                onPressed: selected.isEmpty
                    ? null
                    : () => Navigator.pop(dialogContext, {...selected}),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Generate PDF'),
              ),
            ],
          ),
        ),
      );
    } finally {
      _shopDialogOpen = false;
    }
    if (!mounted || approved == null || approved.isEmpty) return;
    await _downloadShopReport(approved);
  }

  Future<void> _downloadShopReport(Set<String> sections) async {
    if (sections.isEmpty) return;
    final from = _ymd(_reportFrom);
    final to = _ymd(_reportTo);
    setState(() => _downloadingReport = true);
    try {
      final bytes = await widget.api.downloadReport(
        from: from,
        to: to,
        sections: sections,
      );
      final downloaded = await downloadReportPdf(
        'shop-report-$from-to-$to.pdf',
        bytes,
      );
      if (!downloaded && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PDF download is available on web.')),
        );
      }
    } catch (error) {
      if (mounted) _errorSnack(context, error);
    } finally {
      if (mounted) setState(() => _downloadingReport = false);
    }
  }

  String _csvValue(Object? value) {
    final text = value?.toString() ?? '';
    return '"${text.replaceAll('"', '""')}"';
  }

  double _reportNumber(Object? value) => value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '') ?? 0;

  String _accountingCsv(ShopJson report) {
    final rows = <List<Object?>>[
      [
        'Date',
        'Entry type',
        'Reference',
        'Responsible person',
        'Counterparty',
        'Payment method',
        'Amount GHS',
        'Cost of sales GHS',
        'Gross profit GHS',
        'Status',
        'Details',
      ],
    ];
    for (final sale in _maps(report['accountingSales'])) {
      rows.add([
        formatShopAccountingCsvDate(sale['createdAt']),
        'SALE',
        sale['reference'],
        sale['seller'],
        sale['buyer'],
        sale['paymentMethod'],
        sale['net'],
        sale['costOfSales'],
        sale['grossProfit'],
        sale['status'],
        '${sale['units'] ?? 0} units; gross ${_money(sale['gross'])}; refund ${_money(sale['refund'])}',
      ]);
    }
    for (final refund in _maps(report['returns'])) {
      if (refund['refundedAt'] == null ||
          _reportNumber(refund['refund']) == 0) {
        continue;
      }
      rows.add([
        formatShopAccountingCsvDate(refund['refundedAt']),
        'REFUND',
        refund['receipt'],
        refund['requestedBy'],
        refund['buyer'],
        refund['refundMethod'],
        -_reportNumber(refund['refund']),
        -_reportNumber(refund['returnedCost']),
        _reportNumber(refund['returnedCost']) - _reportNumber(refund['refund']),
        refund['status'],
        '${refund['items'] ?? 0} returned units',
      ]);
    }
    for (final count in _maps(report['reconciliations'])) {
      final reference =
          '${count['publicId'] ?? count['reference'] ?? 'RECON-${count['id']}'}';
      final cash = _reportNumber(count['cashVariance']);
      final momo = _reportNumber(count['momoVariance']);
      final stock = (count['stockVarianceUnits'] as num?)?.toInt() ?? 0;
      if (cash != 0) {
        rows.add([
          formatShopAccountingCsvDate(count['decidedAt'] ?? count['cutoff']),
          'RECONCILIATION DIFFERENCE',
          reference,
          count['seller'],
          count['approver'],
          'CASH',
          cash,
          '',
          '',
          count['status'],
          count['decisionNote'],
        ]);
      }
      if (momo != 0) {
        rows.add([
          formatShopAccountingCsvDate(count['decidedAt'] ?? count['cutoff']),
          'RECONCILIATION DIFFERENCE',
          reference,
          count['seller'],
          count['approver'],
          'MOMO',
          momo,
          '',
          '',
          count['status'],
          count['decisionNote'],
        ]);
      }
      if (stock != 0) {
        rows.add([
          formatShopAccountingCsvDate(count['decidedAt'] ?? count['cutoff']),
          'STOCK COUNT DIFFERENCE',
          reference,
          count['seller'],
          count['approver'],
          '',
          '',
          '',
          '',
          count['status'],
          '${stock > 0 ? '+' : ''}$stock units across ${count['stockDifferenceLines']} item lines',
        ]);
      }
    }
    for (final remittance in _maps(report['remittances'])) {
      rows.add([
        formatShopAccountingCsvDate(
          remittance['confirmedAt'] ?? remittance['createdAt'],
        ),
        'CASH REMITTANCE',
        remittance['reference'],
        remittance['sender'],
        remittance['recipient'],
        'CASH',
        remittance['amount'],
        '',
        '',
        remittance['status'],
        'Internal transfer of cash responsibility; not additional income',
      ]);
    }
    for (final held in _maps(report['cashHeld'])) {
      rows.add([
        formatShopAccountingCsvDate(report['to']),
        'CASH RESPONSIBILITY SNAPSHOT',
        'AS-AT-${report['to']}',
        held['person'],
        '',
        'CASH',
        held['amount'],
        '',
        '',
        'CURRENT',
        'Recorded physical cash currently assigned to this person',
      ]);
    }
    for (final adjustment in _maps(report['inventoryAdjustments'])) {
      rows.add([
        formatShopAccountingCsvDate(
          adjustment['decidedAt'] ?? adjustment['submittedAt'],
        ),
        'INVENTORY ADJUSTMENT',
        '${adjustment['publicId'] ?? adjustment['reference'] ?? 'ADJ-${adjustment['id']}'}',
        adjustment['requester'],
        adjustment['approver'],
        '',
        '',
        adjustment['inventoryValueChange'],
        '',
        adjustment['status'],
        '${adjustment['item']} · ${adjustment['difference']} ${adjustment['unit']} · ${adjustment['reason']}',
      ]);
    }
    return rows.map((row) => row.map(_csvValue).join(',')).join('\r\n');
  }

  Future<void> _downloadAccountingCsv() async {
    final report = _report;
    if (report == null || _exportingAccounting) return;
    setState(() => _exportingAccounting = true);
    try {
      final downloaded = await exportShopAccountingCsv(
        'shop-accounting-${_ymd(_reportFrom)}-to-${_ymd(_reportTo)}.csv',
        _accountingCsv(report),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            downloaded
                ? 'Accounting entries exported.'
                : 'CSV download is available on web.',
          ),
        ),
      );
    } catch (error) {
      if (mounted) _errorSnack(context, error);
    } finally {
      if (mounted) setState(() => _exportingAccounting = false);
    }
  }

  Widget _reportsPage() {
    final report = _report ?? <String, dynamic>{};
    final summary = Map<String, dynamic>.from(
      (report['summary'] as Map?) ?? const {},
    );
    final daily = _maps(report['dailySales']);
    final performance = _maps(report['itemPerformance']);
    final inventory = _maps(report['inventory']);
    final inventoryAdjustments = _maps(report['inventoryAdjustments']);
    final staffStock = _maps(report['staffStock']);
    final returns = _maps(report['returns']);
    final accountingSales = _maps(report['accountingSales']);
    final reconciliations = _maps(report['reconciliations']);
    final remittances = _maps(report['remittances']);
    final cashHeld = _maps(report['cashHeld']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Panel(
          title: 'Shop accounting report',
          subtitle: 'Choose a report and reporting period.',
          action: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('shop-export-accounting-csv'),
                onPressed: _report == null || _exportingAccounting
                    ? null
                    : _downloadAccountingCsv,
                icon: _exportingAccounting
                    ? const SizedBox.square(
                        dimension: 17,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.table_view_outlined),
                label: Text(
                  _exportingAccounting ? 'Exporting…' : 'Export accounting CSV',
                ),
              ),
              FilledButton.icon(
                key: const ValueKey('shop-download-report'),
                onPressed: _report == null || _downloadingReport
                    ? null
                    : _choosePdfReportSections,
                icon: _downloadingReport
                    ? const SizedBox.square(
                        dimension: 17,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_outlined),
                label: Text(
                  _downloadingReport ? 'Preparing PDF…' : 'Generate PDF report',
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    label: const Text('Today'),
                    selected: _reportDays == 0,
                    onSelected: (_) => _changeReportRange(0),
                  ),
                  ChoiceChip(
                    label: const Text('Last 7 days'),
                    selected: _reportDays == 7,
                    onSelected: (_) => _changeReportRange(7),
                  ),
                  ChoiceChip(
                    label: const Text('Last 30 days'),
                    selected: _reportDays == 30,
                    onSelected: (_) => _changeReportRange(30),
                  ),
                  ChoiceChip(
                    label: const Text('This term'),
                    selected: _reportDays == -2,
                    onSelected: (_) => _changeReportRange(-2),
                  ),
                  ChoiceChip(
                    label: const Text('This year'),
                    selected: _reportDays == null,
                    onSelected: (_) => _changeReportRange(null),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('shop-custom-report-range'),
                    onPressed: _pickReportRange,
                    icon: const Icon(Icons.date_range_outlined, size: 18),
                    label: Text(
                      'Custom dates: From ${_dateLabel(_reportFrom)} to ${_dateLabel(_reportTo)}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: 340,
                child: DropdownButtonFormField<String>(
                  key: const ValueKey('shop-report-view'),
                  value: _reportView,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Report type'),
                  items: _shopReportTypes.entries
                      .map(
                        (entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => _reportView = value);
                  },
                ),
              ),
            ],
          ),
        ),
        if (_reportLoading) const LinearProgressIndicator(),
        if (_report == null && !_reportLoading)
          _MessageCard(
            icon: Icons.summarize_outlined,
            title: 'Report could not be loaded',
            message: 'Try loading this report again.',
            action: TextButton(
              onPressed: _loadReport,
              child: const Text('Try again'),
            ),
          ),
        if (_report != null) ...[
          const SizedBox(height: 14),
          if (_reportView == 'SUMMARY')
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _Metric(
                  'Net sales',
                  _money(summary['netSales']),
                  Icons.payments_outlined,
                  AppColors.green,
                ),
                _Metric(
                  'Gross profit',
                  _money(summary['grossProfit']),
                  Icons.trending_up_outlined,
                  AppColors.blue,
                ),
                _Metric(
                  'Refunds issued',
                  _money(summary['refunds']),
                  Icons.currency_exchange_outlined,
                  AppColors.amber,
                ),
                _Metric(
                  'Stock value',
                  _money(summary['stockValue']),
                  Icons.inventory_2_outlined,
                  AppColors.green,
                ),
                _Metric(
                  'Net cash sales',
                  _money(summary['netCashSales']),
                  Icons.payments_outlined,
                  AppColors.green,
                ),
                _Metric(
                  'Net Mobile Money',
                  _money(summary['netMomoSales']),
                  Icons.phone_android_outlined,
                  AppColors.blue,
                ),
                _Metric(
                  'Cash remitted',
                  _money(summary['confirmedRemittances']),
                  Icons.swap_horiz_outlined,
                  AppColors.blue,
                ),
                _Metric(
                  'Cash held by staff',
                  _money(summary['cashStillHeld']),
                  Icons.account_balance_wallet_outlined,
                  AppColors.amber,
                ),
              ],
            ),
          if (_reportView == 'SALES_PAYMENTS')
            _Panel(
              title: 'Sales and payment entries',
              subtitle:
                  'Every sale in the selected period, including who collected it and how it was paid.',
              child: accountingSales.isEmpty
                  ? const _Empty('No sales in this period.')
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-accounting-sales-table',
                      rows: accountingSales,
                      initialSortColumn: 0,
                      initialSortAscending: false,
                      rowKey: (row) => 'shop-accounting-sale-${row['id']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Date',
                          sortValue: (row) => _dateValue(row['createdAt']),
                          cell: (row) => Text(_dateLabel(row['createdAt'])),
                        ),
                        _ShopTableColumn(
                          label: 'Receipt',
                          sortValue: (row) => row['reference'],
                          cell: (row) => Text(displayPublicIds('${row['reference']}')),
                        ),
                        _ShopTableColumn(
                          label: 'Buyer',
                          sortValue: (row) => row['buyer'],
                          cell: (row) =>
                              Text('${row['buyer'] ?? 'Not recorded'}'),
                        ),
                        _ShopTableColumn(
                          label: 'Collected by',
                          sortValue: (row) => row['seller'],
                          cell: (row) => Text('${row['seller']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Payment',
                          sortValue: (row) => row['paymentMethod'],
                          cell: (row) => Text(_status(row['paymentMethod'])),
                        ),
                        _ShopTableColumn(
                          label: 'Status',
                          sortValue: (row) => row['status'],
                          cell: (row) => Text(_status(row['status'])),
                        ),
                        _ShopTableColumn(
                          label: 'Net amount',
                          numeric: true,
                          sortValue: (row) => row['net'],
                          cell: (row) => Text(
                            _money(row['net']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        _ShopTableColumn(
                          label: 'Cost of sales',
                          numeric: true,
                          sortValue: (row) => row['costOfSales'],
                          cell: (row) => Text(_money(row['costOfSales'])),
                        ),
                        _ShopTableColumn(
                          label: 'Gross profit',
                          numeric: true,
                          sortValue: (row) => row['grossProfit'],
                          cell: (row) => Text(
                            _money(row['grossProfit']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
            ),
          if (_reportView == 'ADJUSTMENTS')
            _Panel(
              title: 'Inventory adjustments',
              subtitle:
                  'Approved and pending stock corrections, including their financial effect at unit cost.',
              child: inventoryAdjustments.isEmpty
                  ? const _Empty('No inventory adjustments in this period.')
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-accounting-adjustments-table',
                      rows: inventoryAdjustments,
                      initialSortColumn: 0,
                      initialSortAscending: false,
                      rowKey: (row) =>
                          'shop-accounting-adjustment-${row['id']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Date',
                          sortValue: (row) => _dateValue(
                            row['decidedAt'] ?? row['submittedAt'],
                          ),
                          cell: (row) => Text(
                            _dateLabel(row['decidedAt'] ?? row['submittedAt']),
                          ),
                        ),
                        _ShopTableColumn(
                          label: 'Item',
                          sortValue: (row) => row['item'],
                          cell: (row) => Text('${row['item']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Type',
                          sortValue: (row) => row['type'],
                          cell: (row) => Text(_status(row['type'])),
                        ),
                        _ShopTableColumn(
                          label: 'Quantity change',
                          numeric: true,
                          sortValue: (row) => row['difference'],
                          cell: (row) {
                            final difference =
                                (row['difference'] as num?)?.toInt() ?? 0;
                            return Text(
                              '${difference > 0 ? '+' : ''}$difference ${row['unit']}',
                            );
                          },
                        ),
                        _ShopTableColumn(
                          label: 'Value change',
                          numeric: true,
                          sortValue: (row) => row['inventoryValueChange'],
                          cell: (row) => Text(
                            _money(row['inventoryValueChange']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        _ShopTableColumn(
                          label: 'Status',
                          sortValue: (row) => row['status'],
                          cell: (row) => Text(_status(row['status'])),
                        ),
                        _ShopTableColumn(
                          label: 'Requested by',
                          sortValue: (row) => row['requester'],
                          cell: (row) => Text('${row['requester']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Approved by',
                          sortValue: (row) => row['approver'],
                          cell: (row) => Text('${row['approver']}'),
                        ),
                      ],
                    ),
            ),
          if (_reportView == 'RECONCILIATIONS')
            _Panel(
              title: 'Reconciliation decisions',
              subtitle:
                  'Count results and approved differences that changed recorded balances.',
              child: reconciliations.isEmpty
                  ? const _Empty('No reconciliation activity in this period.')
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-accounting-reconciliations-table',
                      rows: reconciliations,
                      initialSortColumn: 0,
                      initialSortAscending: false,
                      rowKey: (row) => 'shop-accounting-recon-${row['id']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Count date',
                          sortValue: (row) => _dateValue(row['cutoff']),
                          cell: (row) => Text(_dateLabel(row['cutoff'])),
                        ),
                        _ShopTableColumn(
                          label: 'Seller counted',
                          sortValue: (row) => row['seller'],
                          cell: (row) => Text('${row['seller']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Counted by',
                          sortValue: (row) => row['counter'],
                          cell: (row) => Text('${row['counter']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Status',
                          sortValue: (row) => row['status'],
                          cell: (row) => Text(_status(row['status'])),
                        ),
                        _ShopTableColumn(
                          label: 'Stock difference',
                          numeric: true,
                          sortValue: (row) => row['stockVarianceUnits'],
                          cell: (row) {
                            final value =
                                (row['stockVarianceUnits'] as num?)?.toInt() ??
                                0;
                            return Text('${value > 0 ? '+' : ''}$value units');
                          },
                        ),
                        _ShopTableColumn(
                          label: 'Cash difference',
                          numeric: true,
                          sortValue: (row) => row['cashVariance'],
                          cell: (row) => Text(_money(row['cashVariance'])),
                        ),
                        _ShopTableColumn(
                          label: 'Mobile Money difference',
                          numeric: true,
                          sortValue: (row) => row['momoVariance'],
                          cell: (row) => Text(_money(row['momoVariance'])),
                        ),
                      ],
                    ),
            ),
          if (_reportView == 'REMITTANCES')
            _Panel(
              title: 'Cash remittances',
              subtitle:
                  '${summary['pendingRemittances'] ?? 0} awaiting confirmation · Internal transfers, not additional sales income.',
              child: remittances.isEmpty
                  ? const _Empty('No cash remittances in this period.')
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-accounting-remittances-table',
                      rows: remittances,
                      initialSortColumn: 0,
                      initialSortAscending: false,
                      rowKey: (row) =>
                          'shop-accounting-remittance-${row['id']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Date',
                          sortValue: (row) => _dateValue(row['createdAt']),
                          cell: (row) => Text(_dateLabel(row['createdAt'])),
                        ),
                        _ShopTableColumn(
                          label: 'Reference',
                          sortValue: (row) => row['reference'],
                          cell: (row) => Text(displayPublicIds('${row['reference']}')),
                        ),
                        _ShopTableColumn(
                          label: 'From',
                          sortValue: (row) => row['sender'],
                          cell: (row) => Text('${row['sender']}'),
                        ),
                        _ShopTableColumn(
                          label: 'To',
                          sortValue: (row) => row['recipient'],
                          cell: (row) => Text('${row['recipient']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Status',
                          sortValue: (row) => row['status'],
                          cell: (row) => Text(_status(row['status'])),
                        ),
                        _ShopTableColumn(
                          label: 'Amount',
                          numeric: true,
                          sortValue: (row) => row['amount'],
                          cell: (row) => Text(
                            _money(row['amount']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
            ),
          if (_reportView == 'CASH_HELD')
            _Panel(
              title: 'Current cash responsibility',
              subtitle:
                  'Who currently holds the physical cash according to sales, refunds, confirmed differences and remittances.',
              child: cashHeld.isEmpty
                  ? const _Empty(
                      'No physical cash is currently assigned to staff.',
                    )
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-accounting-cash-held-table',
                      rows: cashHeld,
                      initialSortColumn: 1,
                      initialSortAscending: false,
                      rowKey: (row) => 'shop-accounting-cash-${row['staffId']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Responsible person',
                          sortValue: (row) => row['person'],
                          cell: (row) => Text('${row['person']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Recorded cash held',
                          numeric: true,
                          sortValue: (row) => row['amount'],
                          cell: (row) => Text(
                            _money(row['amount']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
            ),
          if (_reportView == 'DAILY_SALES')
            _Panel(
              title: 'Sales activity',
              subtitle:
                  '${summary['transactions'] ?? 0} sales · ${summary['unitsSold'] ?? 0} units sold · ${summary['unitsReturned'] ?? 0} returned',
              child: daily.isEmpty
                  ? const _Empty('No sales or refunds in this period.')
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-report-sales-table',
                      rows: daily,
                      initialSortColumn: 0,
                      initialSortAscending: false,
                      rowKey: (row) => 'shop-report-day-${row['date']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Date',
                          sortValue: (row) => _dateValue(row['date']),
                          cell: (row) => Text(_dateLabel(row['date'])),
                        ),
                        _ShopTableColumn(
                          label: 'Sales',
                          numeric: true,
                          sortValue: (row) => row['transactions'],
                          cell: (row) => Text('${row['transactions']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Units',
                          numeric: true,
                          sortValue: (row) => row['units'],
                          cell: (row) => Text('${row['units']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Gross sales',
                          numeric: true,
                          sortValue: (row) => row['grossSales'],
                          cell: (row) => Text(_money(row['grossSales'])),
                        ),
                        _ShopTableColumn(
                          label: 'Refunds',
                          numeric: true,
                          sortValue: (row) => row['refunds'],
                          cell: (row) => Text(_money(row['refunds'])),
                        ),
                        _ShopTableColumn(
                          label: 'Net sales',
                          numeric: true,
                          sortValue: (row) => row['netSales'],
                          cell: (row) => Text(
                            _money(row['netSales']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
            ),
          if (_reportView == 'ITEM_PERFORMANCE')
            _Panel(
              title: 'Item performance',
              subtitle: 'Net quantities and revenue for the selected period.',
              child: performance.isEmpty
                  ? const _Empty('No item activity in this period.')
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-report-performance-table',
                      rows: performance,
                      initialSortColumn: 4,
                      initialSortAscending: false,
                      rowKey: (row) => 'shop-report-item-${row['item']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Item',
                          sortValue: (row) => row['item'],
                          cell: (row) => Text('${row['item']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Category',
                          sortValue: (row) => row['category'],
                          cell: (row) => Text('${row['category']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Sold',
                          numeric: true,
                          sortValue: (row) => row['sold'],
                          cell: (row) => Text('${row['sold']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Returned',
                          numeric: true,
                          sortValue: (row) => row['returned'],
                          cell: (row) => Text('${row['returned']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Net units',
                          numeric: true,
                          sortValue: (row) => row['netUnits'],
                          cell: (row) => Text('${row['netUnits']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Net revenue',
                          numeric: true,
                          sortValue: (row) => row['netRevenue'],
                          cell: (row) => Text(_money(row['netRevenue'])),
                        ),
                      ],
                    ),
            ),
          if (_reportView == 'INVENTORY')
            _Panel(
              title: 'Inventory position',
              subtitle:
                  '${summary['centralUnits'] ?? 0} central · ${summary['staffHeldUnits'] ?? 0} with staff · ${summary['reservedUnits'] ?? 0} reserved · ${summary['quarantinedUnits'] ?? 0} held for inspection',
              child: inventory.isEmpty
                  ? const _Empty('No inventory items.')
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-report-inventory-table',
                      rows: inventory,
                      rowKey: (row) => 'shop-report-inventory-${row['id']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Item',
                          sortValue: (row) => row['item'],
                          cell: (row) => Row(
                            children: [
                              if (row['lowStock'] == true)
                                const Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: Icon(
                                    Icons.warning_amber,
                                    size: 17,
                                    color: AppColors.amber,
                                  ),
                                ),
                              Text('${row['item']}'),
                            ],
                          ),
                        ),
                        for (final column in const [
                          ('Central', 'central'),
                          ('With staff', 'withStaff'),
                          ('Reserved', 'reserved'),
                          ('Held for inspection', 'quarantined'),
                          ('Available', 'available'),
                          ('Total', 'totalOnHand'),
                        ])
                          _ShopTableColumn(
                            label: column.$1,
                            numeric: true,
                            sortValue: (row) => row[column.$2],
                            cell: (row) => Text('${row[column.$2]}'),
                          ),
                        _ShopTableColumn(
                          label: 'Cost value',
                          numeric: true,
                          sortValue: (row) => row['costValue'],
                          cell: (row) => Text(_money(row['costValue'])),
                        ),
                      ],
                    ),
            ),
          if (_reportView == 'STAFF_STOCK')
            _Panel(
              title: 'Stock held by staff',
              subtitle: 'Custody, availability and released stock value.',
              child: staffStock.isEmpty
                  ? const _Empty('No stock is currently held by staff.')
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-report-staff-stock-table',
                      rows: staffStock,
                      rowKey: (row) => 'shop-report-staff-${row['id']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Staff member',
                          sortValue: (row) => row['staff'],
                          cell: (row) => Text('${row['staff']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Item',
                          sortValue: (row) => row['item'],
                          cell: (row) => Text('${row['item']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Held',
                          numeric: true,
                          sortValue: (row) => row['held'],
                          cell: (row) => Text('${row['held']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Reserved',
                          numeric: true,
                          sortValue: (row) => row['reserved'],
                          cell: (row) => Text('${row['reserved']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Available',
                          numeric: true,
                          sortValue: (row) => row['available'],
                          cell: (row) => Text('${row['available']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Released value',
                          numeric: true,
                          sortValue: (row) => row['cashExpected'],
                          cell: (row) => Text(_money(row['cashExpected'])),
                        ),
                      ],
                    ),
            ),
          if (_reportView == 'RETURNS')
            _Panel(
              title: 'Returns and refunds',
              subtitle:
                  '${summary['returnRequests'] ?? 0} requests · ${summary['pendingReturns'] ?? 0} still pending',
              child: returns.isEmpty
                  ? const _Empty('No return or refund activity in this period.')
                  : _ModernShopTable<ShopJson>(
                      tableKey: 'shop-report-returns-table',
                      rows: returns,
                      initialSortColumn: 0,
                      initialSortAscending: false,
                      rowKey: (row) => 'shop-report-return-${row['id']}',
                      columns: [
                        _ShopTableColumn(
                          label: 'Requested',
                          sortValue: (row) => _dateValue(row['requestedAt']),
                          cell: (row) => Text(_dateLabel(row['requestedAt'])),
                        ),
                        _ShopTableColumn(
                          label: 'Receipt',
                          sortValue: (row) => row['receipt'],
                          cell: (row) => Text('${row['receipt']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Buyer',
                          sortValue: (row) => row['buyer'],
                          cell: (row) => Text('${row['buyer']}'),
                        ),
                        _ShopTableColumn(
                          label: 'Request',
                          sortValue: (row) => row['type'],
                          cell: (row) =>
                              Text(_returnType(row['type'], row['outcome'])),
                        ),
                        _ShopTableColumn(
                          label: 'Status',
                          sortValue: shopReturnStatusCode,
                          cell: (row) =>
                              _returnStatusChip(shopReturnStatusCode(row)),
                        ),
                        _ShopTableColumn(
                          label: 'Refund',
                          numeric: true,
                          sortValue: (row) => row['refund'],
                          cell: (row) => Text(_money(row['refund'])),
                        ),
                      ],
                    ),
            ),
        ],
      ],
    );
  }

  Widget _returnsPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<_ReturnSection>(
          key: const ValueKey('shop-return-sections'),
          segments: [
            ButtonSegment(
              value: _ReturnSection.customer,
              icon: const Icon(Icons.assignment_return_outlined),
              label: Text(
                _countLabel(
                  'Customer returns',
                  _pendingCustomerReturns(_scopedCustomerReturns),
                ),
              ),
            ),
            ButtonSegment(
              value: _ReturnSection.staff,
              icon: const Icon(Icons.move_to_inbox_outlined),
              label: Text(
                _countLabel(
                  'Stock hand-backs',
                  _pendingStaffReturns(_scopedStaffReturns),
                ),
              ),
            ),
          ],
          selected: {_returnSection},
          onSelectionChanged: (value) {
            setState(() => _returnSection = value.first);
            unawaited(_refreshOnNavigation());
          },
        ),
      ),
      const SizedBox(height: 14),
      if (_returnSection == _ReturnSection.customer)
        _Panel(
          title: 'Customer returns and refunds',
          subtitle:
              'Returned goods stay unavailable until approval. Refunds are recorded separately from the original sale.',
          child: _scopedCustomerReturns.isEmpty
              ? _Empty(
                  _sellerScopeId == null
                      ? 'No customer return or cancellation requests.'
                      : 'No customer returns were found for this seller.',
                )
              : _ModernShopTable<ShopJson>(
                  tableKey: 'shop-customer-returns-table',
                  rows: _scopedCustomerReturns,
                  showHorizontalScrollbar: true,
                  initialSortColumn: 1,
                  initialSortAscending: false,
                  rowKey: (row) => 'shop-customer-return-${row['id']}',
                  onRowTap: _showCustomerReturnDetails,
                  columns: [
                    _ShopTableColumn(
                      label: 'Actions',
                      cell: _customerReturnActions,
                    ),
                    _ShopTableColumn(
                      label: 'Requested',
                      sortValue: (row) => _dateValue(row['requestedAt']),
                      cell: (row) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_dateLabel(row['requestedAt'])),
                          Text(
                            _timeLabel(row['requestedAt']),
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _ShopTableColumn(
                      label: 'Receipt',
                      sortValue: (row) => row['receiptReference'],
                      cell: (row) => Text('${row['receiptReference']}'),
                    ),
                    _ShopTableColumn(
                      label: 'Buyer',
                      sortValue: (row) => row['buyerName'],
                      cell: (row) => Text('${row['buyerName']}'),
                    ),
                    _ShopTableColumn(
                      label: 'Items',
                      sortValue: (row) => _maps(
                        row['lines'],
                      ).map((line) => '${line['itemName']}').join(', '),
                      cell: (row) => _CollectionItemsText(
                        row['lines'],
                        maxWidth: 260,
                        maxLines: 2,
                      ),
                    ),
                    _ShopTableColumn(
                      label: 'Request',
                      sortValue: (row) => row['requestType'],
                      cell: (row) =>
                          Text(_returnType(row['requestType'], row['outcome'])),
                    ),
                    _ShopTableColumn(
                      label: 'Refund',
                      numeric: true,
                      sortValue: (row) => row['refundAmount'],
                      cell: (row) => Text(_money(row['refundAmount'])),
                    ),
                    _ShopTableColumn(
                      label: 'Status',
                      sortValue: shopReturnStatusCode,
                      cell: (row) =>
                          _returnStatusChip(shopReturnStatusCode(row)),
                    ),
                  ],
                ),
        )
      else
        _Panel(
          title: 'Staff stock hand-backs',
          subtitle:
              'Stock returns to inventory only after another store person counts and receives it.',
          child: _scopedStaffReturns.isEmpty
              ? _Empty(
                  _sellerScopeId == null
                      ? 'No staff stock hand-backs have been requested.'
                      : 'No stock hand-backs were found for this seller.',
                )
              : _ModernShopTable<ShopJson>(
                  tableKey: 'shop-staff-returns-table',
                  rows: _scopedStaffReturns,
                  showHorizontalScrollbar: true,
                  pinFirst: (row) => row['status'] == 'PENDING_RECEIPT',
                  initialSortColumn: 3,
                  initialSortAscending: false,
                  rowKey: (row) => 'shop-staff-return-${row['id']}',
                  columns: [
                    _ShopTableColumn(
                      label: 'Actions',
                      cell: _staffReturnActions,
                    ),
                    _ShopTableColumn(
                      label: 'Item',
                      sortValue: (row) => row['itemName'],
                      cell: (row) => Text('${row['itemName']}'),
                    ),
                    _ShopTableColumn(
                      label: 'Staff member',
                      sortValue: (row) => row['holderName'],
                      cell: (row) => Text('${row['holderName']}'),
                    ),
                    _ShopTableColumn(
                      label: 'Requested',
                      sortValue: (row) => _dateValue(row['requestedAt']),
                      cell: (row) => Text(_dateLabel(row['requestedAt'])),
                    ),
                    _ShopTableColumn(
                      label: 'Handing back',
                      numeric: true,
                      sortValue: (row) => row['requestedQuantity'],
                      cell: (row) => Text('${row['requestedQuantity']}'),
                    ),
                    _ShopTableColumn(
                      label: 'Received',
                      numeric: true,
                      sortValue: (row) => row['receivedQuantity'] ?? -1,
                      cell: (row) => Text('${row['receivedQuantity'] ?? '—'}'),
                    ),
                    _ShopTableColumn(
                      label: 'Status',
                      sortValue: (row) => row['status'],
                      cell: (row) => _returnStatusChip('${row['status']}'),
                    ),
                  ],
                ),
        ),
    ],
  );

  String _returnType(dynamic type, [dynamic outcome]) =>
      type == 'UNCOLLECTED_CANCELLATION'
      ? 'Cancel uncollected order'
      : switch (outcome) {
          'REFUND' => 'Return and refund',
          'REPLACEMENT' => 'Return and replace',
          'RETURN_ONLY' => 'Return only',
          _ => 'Customer return',
        };

  Widget _returnStatusChip(String status) {
    final color = switch (status) {
      'COMPLETED' ||
      'REFUNDED' ||
      'FULLY_REFUNDED' ||
      'PARTIALLY_REFUNDED' => AppColors.green,
      'REJECTED' || 'DISCREPANCY' => AppColors.red,
      'REFUND_PENDING' ||
      'REPLACEMENT_PENDING' ||
      'PENDING_APPROVAL' ||
      'PENDING_RECEIPT' => AppColors.amber,
      _ => AppColors.blue,
    };
    return Chip(
      visualDensity: VisualDensity.compact,
      label: Text(_status(status)),
      backgroundColor: color.withValues(alpha: .1),
      side: BorderSide(color: color.withValues(alpha: .25)),
    );
  }

  Widget _customerReturnActions(ShopJson row) {
    final current = _context?['currentUserId'];
    if (_managerWorkspace &&
        row['status'] == 'PENDING_APPROVAL' &&
        row['approverId'] == current &&
        row['requestedBy'] != current) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          TextButton(
            onPressed: () => _decideCustomerReturn(row, false),
            child: const Text('Reject'),
          ),
          FilledButton(
            key: ValueKey('shop-approve-return-${row['id']}'),
            onPressed: () => _decideCustomerReturn(row, true),
            child: const Text('Approve'),
          ),
        ],
      );
    }
    if (_sellerWorkspace &&
        row['status'] == 'REPLACEMENT_PENDING' &&
        row['replacementHolderId'] == _currentUserId) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          TextButton(
            onPressed: () => _showCustomerReturnDetails(row),
            child: const Text('View'),
          ),
          FilledButton(
            key: ValueKey('shop-replace-${row['id']}'),
            onPressed: _reconciliationLocked
                ? null
                : () => _dialog(
                    _ReplacementReleaseDialog(api: widget.api, row: row),
                  ),
            child: const Text('Release replacement'),
          ),
        ],
      );
    }
    if (row['status'] == 'REFUND_PENDING') {
      if (_managerWorkspace && _context?['canRecordRefundPayments'] == true) {
        return FilledButton(
          key: ValueKey('shop-record-refund-${row['id']}'),
          onPressed: () => _recordCustomerRefund(row),
          child: const Text('Record paid refund'),
        );
      }
      return TextButton(
        onPressed: () => _showCustomerReturnDetails(row),
        child: const Text('Awaiting Accounting payment'),
      );
    }
    return TextButton(
      onPressed: () => _showCustomerReturnDetails(row),
      child: const Text('View'),
    );
  }

  Widget _staffReturnActions(ShopJson row) {
    final canReceive =
        _managerWorkspace &&
        _context?['canReceiveStaffReturns'] == true &&
        row['holderId'] != _context?['currentUserId'];
    if (row['status'] == 'PENDING_RECEIPT') {
      if (!canReceive) {
        return Text(
          row['holderId'] == _currentUserId
              ? 'Awaiting another receiver'
              : 'Awaiting store receipt',
        );
      }
      return _receiptRowActions(
        problemKey: ValueKey('shop-staff-return-problem-${row['id']}'),
        confirmKey: ValueKey('shop-receive-staff-return-${row['id']}'),
        onProblem: _answeringStaffReturn
            ? null
            : () => _answerStaffReturn(row, false),
        onConfirm: _answeringStaffReturn
            ? null
            : () => _answerStaffReturn(row, true),
      );
    }
    if (row['status'] == 'COMPLETED') {
      return const Text(
        'Receipt confirmed',
        style: TextStyle(color: AppColors.green),
      );
    }
    return const SizedBox.shrink();
  }

  Future<void> _answerStaffReturn(ShopJson row, bool receive) async {
    if (_answeringStaffReturn) return;
    setState(() => _answeringStaffReturn = true);
    try {
      if (receive) {
        await _dialog(
          _ReceiveStaffReturnDialog(api: widget.api, staffReturn: row),
        );
      } else {
        await _rejectStaffReturn(row);
      }
    } finally {
      if (mounted) setState(() => _answeringStaffReturn = false);
    }
  }

  Future<void> _decideCustomerReturn(ShopJson row, bool approve) async {
    if (_shopDialogOpen) return;
    _shopDialogOpen = true;
    try {
      String? reason;
      if (!approve) {
        reason = await _showShopReasonDialog(
          context,
          title: row['requestType'] == 'UNCOLLECTED_CANCELLATION'
              ? 'Reject cancellation request?'
              : 'Reject return request?',
          label: 'Reason',
          submitText: 'Reject request',
          maxLength: 1000,
        );
        if (reason == null || !mounted) return;
      } else {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: Text(
              row['requestType'] == 'UNCOLLECTED_CANCELLATION'
                  ? 'Approve cancellation?'
                  : 'Approve return?',
            ),
            scrollable: true,
            content: _customerReturnSummary(row, approving: true),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Back'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Approve'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
      }
      try {
        await widget.api.decideCustomerReturn(
          row,
          approve ? 'APPROVE' : 'REJECT',
          reason: reason,
        );
        await _load();
      } catch (e) {
        if (mounted) _errorSnack(context, e);
      }
    } finally {
      _shopDialogOpen = false;
    }
  }

  Future<void> _recordCustomerRefund(ShopJson row) async {
    if (_shopDialogOpen) return;
    _shopDialogOpen = true;
    try {
      final recorded = await showShopRefundPaymentDialog(
        context: context,
        api: widget.api.refundFinanceApi,
        schoolId: widget.api.schoolId,
        row: row,
      );
      if (recorded && mounted) await _load();
    } finally {
      _shopDialogOpen = false;
    }
  }

  Future<void> _rejectStaffReturn(ShopJson row) async {
    final reason = await _showShopReasonDialog(
      context,
      title: 'Report hand-back problem',
      label: 'What is wrong?',
      hint: 'Items were not presented or cannot be counted',
      submitText: 'Record problem',
      maxLength: 1000,
    );
    if (reason == null || !mounted) return;
    try {
      await widget.api.receiveStaffReturn(row, action: 'REJECT', note: reason);
      await _load();
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    }
  }

  ShopJson? _receiptForSale(ShopJson sale) {
    for (final receipt in _receipts) {
      if (sale['id'] != null && receipt['sale']?['id'] == sale['id']) {
        return receipt;
      }
    }
    return null;
  }

  String? _saleReceiptReference(ShopJson sale) =>
      (sale['receiptReference'] ?? _receiptForSale(sale)?['reference'])
          as String?;

  bool _canRequestCancellation(ShopJson receipt) =>
      _awaitingCollection(receipt) &&
      receipt['partiallyCollected'] != true &&
      (_issuedByMe(receipt) ||
          _canReleaseReceipt(receipt) ||
          (_managerWorkspace && _shopManagement));

  bool _canRequestSaleCancellation(ShopJson sale) {
    final receipt = _receiptForSale(sale);
    if (receipt != null) return _canRequestCancellation(receipt);
    return _awaitingCollection(sale) &&
        !_maps(sale['lines']).any((line) => line['releasedAt'] != null) &&
        _saleReceiptReference(sale) != null &&
        (_currentUserId == sale['processedBy'] ||
            (_managerWorkspace && _shopManagement));
  }

  Future<void> _requestCancellationForSale(ShopJson sale) async {
    try {
      final reference = _saleReceiptReference(sale);
      if (reference == null) return;
      final receipts = await widget.api.receipts(query: reference);
      if (!mounted) return;
      final receipt = receipts.cast<ShopJson?>().firstWhere(
        (row) => row?['reference'] == reference,
        orElse: () => null,
      );
      if (receipt == null || !_canRequestCancellation(receipt)) {
        _errorSnack(
          context,
          'This order is no longer available for cancellation. Refresh and review its status.',
        );
        return;
      }
      await _dialog(
        _CancellationRequestDialog(
          api: widget.api,
          receipt: receipt,
          approvers: _maps(_context?['returnApprovers']),
        ),
      );
    } catch (error) {
      if (mounted) _errorSnack(context, error);
    }
  }

  Future<void> _viewSaleReceipt(ShopJson sale) async {
    try {
      var receipt = _receiptForSale(sale);
      if (receipt == null) {
        final reference = _saleReceiptReference(sale);
        if (reference == null) return;
        final matches = await widget.api.receipts(query: reference);
        for (final match in matches) {
          if (match['sale']?['id'] == sale['id']) {
            receipt = match;
            break;
          }
        }
      }
      if (!mounted) return;
      if (receipt == null) {
        _errorSnack(
          context,
          'This receipt is unavailable. Refresh and try again.',
        );
        return;
      }
      await _showIssuedReceipt(receipt);
    } catch (error) {
      if (mounted) _errorSnack(context, error);
    }
  }

  Future<void> _showSaleDetails(ShopJson sale) async {
    if (_shopDialogOpen) return;
    _shopDialogOpen = true;
    String? action;
    try {
      action = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Sale details'),
          scrollable: true,
          content: SizedBox(
            width: 650,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${sale['buyerName'] ?? sale['studentName'] ?? 'Buyer'}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                ShopReviewSummary(
                  label: 'Sale total',
                  value: _money(sale['totalAmount']),
                ),
                if (shopRefundStatusLabel(sale['status']) != null) ...[
                  Text(
                    shopRefundStatusLabel(sale['status'])!,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text('Refunded to date: ${_money(sale['refundedAmount'])}'),
                  Text(
                    'Net payment: ${_money(sale['netAmount'] ?? ((sale['totalAmount'] as num? ?? 0) - (sale['refundedAmount'] as num? ?? 0)))}',
                  ),
                ],
                const SizedBox(height: 12),
                for (final line in groupShopReceiptLines(_maps(sale['lines'])))
                  ListTile(
                    dense: true,
                    title: ShopReviewText(
                      value: '${line['quantity']}',
                      suffix: ' × ${line['itemName']}',
                    ),
                    subtitle: Text(switch (sale['status']) {
                      'PENDING_COLLECTION' || 'PENDING_PICKUP' =>
                        line['holderName'] == null
                            ? 'Awaiting collection'
                            : "${line['holderName']} · ${line['releasedAt'] == null ? 'Awaiting collection' : 'Collected'}",
                      'CANCELLATION_PENDING' =>
                        'Cancellation awaiting approval',
                      _ =>
                        '${line['returnableQuantity'] ?? 0} available to return',
                    }),
                    trailing: Text(_money(line['lineTotal'])),
                  ),
              ],
            ),
          ),
          actions: [
            if (_canRequestSaleCancellation(sale))
              TextButton(
                key: ValueKey('shop-cancel-sale-${sale['id']}'),
                onPressed: () => Navigator.pop(dialogContext, 'cancel'),
                child: const Text('Request cancellation'),
              ),
            if (_saleReceiptReference(sale) != null)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, 'receipt'),
                child: const Text('View receipt'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } finally {
      _shopDialogOpen = false;
    }
    if (!mounted) return;
    if (action == 'cancel') await _requestCancellationForSale(sale);
    if (action == 'receipt') await _viewSaleReceipt(sale);
  }

  Future<void> _showCustomerReturnDetails(ShopJson row) => _dialog(
    AlertDialog(
      title: Text(_returnType(row['requestType'], row['outcome'])),
      scrollable: true,
      content: _customerReturnSummary(row),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Widget _customerReturnSummary(ShopJson row, {bool approving = false}) {
    final refund = (row['outcome'] ?? 'REFUND') == 'REFUND';
    final lines = groupShopReceiptLines(_maps(row['lines']));
    final status = _returnStatusChip(shopReturnStatusCode(row));
    final amountLabel = approving
        ? 'Refund to approve'
        : switch (row['status']) {
            'COMPLETED' => 'Paid refund',
            'REFUND_PENDING' => 'Approved refund',
            _ => 'Requested refund',
          };
    return SizedBox(
      width: 500,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (refund)
            _RefundAmountSummary(
              label: amountLabel,
              amount: row['refundAmount'],
              status: approving ? null : status,
            )
          else if (!approving)
            status,
          const SizedBox(height: 12),
          Text(
            '${row['buyerName']} · ${row['receiptReference']}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (refund && row['saleTotal'] != null)
            Text(
              'Original payment: ${_money(row['saleTotal'])}',
              style: const TextStyle(color: AppColors.muted),
            ),
          if (refund && (row['saleRefundedAmount'] as num? ?? 0) > 0)
            Text(
              'Refunded to date: ${_money(row['saleRefundedAmount'])}',
              style: const TextStyle(color: AppColors.muted),
            ),
          const SizedBox(height: 8),
          for (final line in lines)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: ShopReviewText(
                value: '${line['quantity']}',
                suffix: ' × ${line['itemName']}',
              ),
              subtitle: Text(_status(line['condition'])),
              trailing: refund && lines.length > 1
                  ? Text(_money(line['lineTotal']))
                  : null,
            ),
          const Divider(),
          if ((row['reason']?.toString().trim() ?? '').isNotEmpty) ...[
            const Text('Reason', style: TextStyle(color: AppColors.muted)),
            Text(
              '${row['reason']}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              if (row['requestedByName'] != null)
                Text('Requested by ${row['requestedByName']}'),
              if (!approving && row['approverName'] != null)
                Text('Approver: ${row['approverName']}'),
            ],
          ),
          if (approving || row['status'] == 'REFUND_PENDING') ...[
            const SizedBox(height: 12),
            Text(
              approving
                  ? switch (row['outcome']) {
                      'REPLACEMENT' =>
                        'Approval reserves replacement stock with ${row['replacementHolderName']}.',
                      'RETURN_ONLY' => 'Approve the stock return only.',
                      _ =>
                        row['requestType'] == 'UNCOLLECTED_CANCELLATION'
                            ? 'Approval releases the stock reservation and creates a refund requisition against the main school account.'
                            : 'Approval creates a refund requisition against the main school account.',
                    }
                  : 'Awaiting payment in Accounting → Shop refunds.',
              style: const TextStyle(color: AppColors.muted),
            ),
          ],
          if (!approving && row['requisitionCode'] != null) ...[
            const SizedBox(height: 8),
            Text('Requisition ${row['requisitionCode']}'),
          ],
          if (!approving && row['accountingBook'] != null) ...[
            const SizedBox(height: 8),
            Text('Accounting book: ${row['accountingBook']}'),
            if (row['refundReference'] != null)
              Text('Payment reference: ${row['refundReference']}'),
          ],
          if (!approving && row['replacementHolderName'] != null)
            Text('Replacement stock holder: ${row['replacementHolderName']}'),
          if (!approving &&
              row['replacementToken'] != null &&
              row['status'] == 'REPLACEMENT_PENDING') ...[
            const SizedBox(height: 8),
            const Text('Replacement collection token'),
            SelectableText(
              '${row['replacementToken']}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
            ),
          ],
          if (!approving && row['replacementReleasedAt'] != null)
            Text('Replacement released by ${row['replacementReleasedByName']}'),
          if (!approving && row['refundedByName'] != null)
            Text(
              'Refunded by ${row['refundedByName']} via ${_status(row['refundMethod'])}',
            ),
        ],
      ),
    );
  }

  Widget _shopStaffPage() {
    final query = _shopStaffSearch.text.trim().toLowerCase();
    final rows = _shopStaffRows.where((person) {
      final searchable = [
        person['name'],
        person['username'],
        person['schoolRole'],
        ..._shopPermissionLabels(person),
      ].whereType<Object>().join(' ').toLowerCase();
      return searchable.contains(query);
    }).toList();
    return _Panel(
      title: 'Shop staff',
      subtitle:
          'Manage seller, cashier and office manager permissions for each staff member.',
      action: FilledButton.icon(
        key: const ValueKey('shop-add-staff'),
        onPressed: () => _editShopStaff(),
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Add shop staff'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 340,
            child: TextField(
              key: const ValueKey('shop-staff-directory-search'),
              controller: _shopStaffSearch,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Search shop staff',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            _Empty(
              query.isEmpty
                  ? 'No shop staff have been assigned yet.'
                  : 'No shop staff match your search.',
            )
          else
            _ModernShopTable<ShopJson>(
              tableKey: 'shop-staff-table',
              rows: rows,
              initialSortColumn: 1,
              showHorizontalScrollbar: true,
              rowKey: (row) => 'shop-staff-${row['userId']}',
              columns: [
                _ShopTableColumn(
                  label: 'Actions',
                  cell: (row) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        key: ValueKey('shop-view-staff-${row['userId']}'),
                        onPressed: () => _viewSellerProfile(row),
                        child: const Text('View activity'),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        key: ValueKey('shop-edit-permissions-${row['userId']}'),
                        onPressed: row['activeStaff'] == true
                            ? () => _editShopStaff(row)
                            : null,
                        child: const Text('Edit permissions'),
                      ),
                    ],
                  ),
                ),
                _ShopTableColumn(
                  label: 'Staff member',
                  sortValue: (row) => row['name'],
                  cell: (row) => Text(
                    '${row['name']}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                _ShopTableColumn(
                  label: 'School role',
                  sortValue: (row) => row['schoolRole'],
                  cell: (row) => Text(
                    row['schoolRole'] == null
                        ? 'Staff member'
                        : _status(row['schoolRole']),
                  ),
                ),
                _ShopTableColumn(
                  label: 'Shop permissions',
                  sortValue: (row) => _shopPermissionLabels(row).join(', '),
                  cell: (row) {
                    final permissions = _shopPermissionLabels(row);
                    if (permissions.isEmpty) {
                      return const Text(
                        'No active permissions',
                        style: TextStyle(color: AppColors.muted),
                      );
                    }
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final permission in permissions)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: row['activeStaff'] == true
                                  ? AppColors.greenSoft
                                  : AppColors.background,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              permission,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                _ShopTableColumn(
                  label: 'Status',
                  sortValue: (row) => row['active'] == true ? 1 : 0,
                  cell: (row) => Text(
                    row['activeStaff'] != true
                        ? 'Inactive staff'
                        : row['active'] == true
                        ? 'Active'
                        : 'Disabled',
                    style: TextStyle(
                      color: row['active'] == true
                          ? AppColors.green
                          : AppColors.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _editShopStaff([ShopJson? person]) => _dialog(
    _ShopStaffPermissionsDialog(
      api: widget.api,
      staff: _maps(_context?['staff']),
      roles: _roles,
      canAssignManagers: _canAssignManagers,
      initialStaff: person,
    ),
  );

  Future<ShopJson> _loadSellerProfileReport() async {
    final today = DateTime.now();
    final initial = await widget.api.reportSummary(
      from: _ymd(today.subtract(const Duration(days: 29))),
      to: _ymd(today),
    );
    final termFrom = _shopDate(initial['termFrom']);
    if (termFrom == null || !termFrom.isBefore(today)) return initial;
    return widget.api.reportSummary(from: _ymd(termFrom), to: _ymd(today));
  }

  Future<void> _viewSellerProfile(ShopJson seller) async {
    if (_shopDialogOpen) return;
    _shopDialogOpen = true;
    try {
      final reportFuture = _loadSellerProfileReport();
      await showDialog<void>(
        context: context,
        builder: (_) => FutureBuilder<ShopJson>(
          future: reportFuture,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return AlertDialog(
                title: Text('${seller['name']}'),
                content: Text(
                  'Unable to load staff activity: ${snapshot.error}',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              );
            }
            if (!snapshot.hasData) {
              return const AlertDialog(
                content: SizedBox(
                  width: 520,
                  height: 180,
                  child: Center(child: CircularProgressIndicator()),
                ),
              );
            }
            return _SellerProfileDialog(
              seller: seller,
              report: snapshot.data!,
              auditEvents: _auditEvents,
              onShowOnlySeller: () {
                Navigator.pop(context);
                setState(() => _sellerScopeId = seller['userId'] as int?);
              },
            );
          },
        ),
      );
    } finally {
      _shopDialogOpen = false;
    }
  }

  Widget _auditPage() => _Panel(
    title: 'Shop audit trail',
    subtitle:
        'Who changed stock, received payment, released goods or reviewed an account.',
    child: TransactionHistory(
      key: ValueKey((widget.api.schoolId, _sellerScopeId, _dataRevision)),
      load: (page, _, _, dates, _) => widget.api.auditHistory(
        page: page,
        actorId: _sellerScopeId,
        dates: dates,
      ),
      buildRow: (event) => ListTile(
        dense: true,
        leading: const Icon(Icons.history_outlined),
        title: Text(
          '${_status(event['action'])} · ${_status(event['entityType'])}',
        ),
        subtitle: Text('${event['actorName']} · ${event['details'] ?? ''}'),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _dateLabel(event['occurredAt']),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              _timeLabel(event['occurredAt']),
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _issuedReceiptsTable({
    required String emptyMessage,
    required String tableKey,
    required List<ShopJson> selectedReceipts,
  }) {
    final receipts = selectedReceipts;
    if (receipts.isEmpty) return _Empty(emptyMessage);
    return _ModernShopTable<ShopJson>(
      tableKey: tableKey,
      rows: receipts,
      initialSortColumn: 0,
      initialSortAscending: false,
      rowKey: (row) => 'shop-issued-receipt-${row['id']}',
      onRowTap: _showIssuedReceipt,
      columns: [
        _ShopTableColumn(
          label: 'Date',
          sortValue: (row) => _dateValue(row['issuedAt']),
          cell: (row) => Column(
            key: ValueKey('shop-open-receipt-row-${row['id']}'),
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _dateLabel(row['issuedAt']),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (_timeLabel(row['issuedAt']).isNotEmpty)
                Text(
                  _timeLabel(row['issuedAt']),
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
            ],
          ),
        ),
        _ShopTableColumn(
          label: 'Receipt',
          sortValue: (row) => row['reference'],
          cell: (row) => Text(
            displayPublicIds('${row['reference']}'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        _ShopTableColumn(
          label: 'Buyer',
          sortValue: _receiptBuyer,
          cell: (row) => Text(_receiptBuyer(row)),
        ),
        _ShopTableColumn(
          label: 'Items',
          sortValue: (row) => _maps(row['sale']?['lines']).length,
          cell: (row) => Text(_receiptItemSummary(row)),
        ),
        _ShopTableColumn(
          label: 'Payment',
          sortValue: (row) => row['sale']?['paymentMethod'],
          cell: (row) =>
              Text(_status(row['sale']?['paymentMethod'] ?? 'Not recorded')),
        ),
        _ShopTableColumn(
          label: 'Status',
          sortValue: (row) => row['status'],
          cell: (row) => Text(
            row['partiallyCollected'] == true && _awaitingCollection(row)
                ? 'Partially collected'
                : _status(row['status']),
          ),
        ),
        _ShopTableColumn(
          label: 'Amount',
          numeric: true,
          sortValue: (row) => row['sale']?['totalAmount'],
          cell: (row) => Text(_money(row['sale']?['totalAmount'])),
        ),
        _ShopTableColumn(
          label: 'Actions',
          cell: (row) => TextButton(
            key: ValueKey('shop-open-receipt-${row['id']}'),
            onPressed: () => _showIssuedReceipt(row),
            child: const Text('View receipt'),
          ),
        ),
      ],
    );
  }

  String _receiptItemSummary(ShopJson receipt) {
    final lines = groupShopReceiptLines(_maps(receipt['sale']?['lines']));
    final quantity = lines.fold<int>(
      0,
      (total, line) => total + ((line['quantity'] ?? 0) as num).toInt(),
    );
    final types = lines
        .map((line) => line['itemId'] ?? line['itemName'])
        .toSet()
        .length;
    final typeLabel = types == 1 ? 'item type' : 'item types';
    final unitLabel = quantity == 1 ? 'unit' : 'units';
    return '$types $typeLabel · $quantity $unitLabel';
  }

  Future<void> _showIssuedReceipt(ShopJson receipt) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _ShopReceiptDialog(
        receipt: receipt,
        schoolName: '${_context?['schoolName'] ?? 'School shop'}',
        title: 'Receipt',
        onDone: () => Navigator.pop(dialogContext),
        additionalActions: [
          if (_canRequestCancellation(receipt))
            TextButton(
              key: ValueKey('shop-request-cancellation-${receipt['id']}'),
              onPressed: () {
                Navigator.pop(dialogContext);
                _dialog(
                  _CancellationRequestDialog(
                    api: widget.api,
                    receipt: receipt,
                    approvers: _maps(_context?['returnApprovers']),
                  ),
                );
              },
              child: const Text('Request cancellation'),
            ),
        ],
      ),
    );
  }
}

bool _awaitingCollection(ShopJson receipt) =>
    const {'PENDING_COLLECTION', 'PENDING_PICKUP'}.contains(receipt['status']);

bool _alreadyCollected(ShopJson receipt) =>
    const {'COLLECTED', 'REDEEMED'}.contains(receipt['status']);

String _receiptBuyer(ShopJson r) =>
    '${r['sale']?['buyerName'] ?? r['sale']?['studentName'] ?? 'Buyer'}';

String _collectionLineSummary(dynamic value) {
  final lines = groupShopReceiptLines(_maps(value));
  if (lines.isEmpty) return 'No items';
  final first = lines.first;
  final summary = "${first['quantity']} × ${first['itemName']}";
  return lines.length == 1 ? summary : '$summary + ${lines.length - 1} more';
}

class _CollectionItemsText extends StatelessWidget {
  const _CollectionItemsText(
    this.lines, {
    this.maxWidth = 220,
    this.maxLines = 1,
  });
  final dynamic lines;
  final double maxWidth;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: groupShopReceiptLines(
      _maps(lines),
    ).map((line) => "${line['quantity']} × ${line['itemName']}").join('\n'),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Text(
        _collectionLineSummary(lines),
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
  );
}

class _ReleaseGoodsDialog extends StatefulWidget {
  const _ReleaseGoodsDialog({
    required this.api,
    required this.canRelease,
    required this.canRequestCancellation,
    required this.approvers,
    required this.replacements,
  });
  final ShopApiClient api;
  final bool Function(ShopJson) canRelease;
  final bool Function(ShopJson) canRequestCancellation;
  final List<ShopJson> approvers;
  final List<ShopJson> replacements;

  @override
  State<_ReleaseGoodsDialog> createState() => _ReleaseGoodsDialogState();
}

class _ReleaseGoodsDialogState extends State<_ReleaseGoodsDialog> {
  String _query = '';
  List<ShopJson> _matches = [];
  bool _searched = false;
  bool _searching = false;
  bool _releasing = false;

  Future<void> _find() async {
    final query = _query.trim();
    if (query.length < 2 || _searching) return;
    setState(() {
      _searching = true;
      _searched = false;
      _matches = [];
    });
    try {
      final rows = await widget.api.receipts(query: query, forRelease: true);
      if (mounted && _query.trim() == query) {
        setState(() {
          _matches = rows.where(widget.canRelease).toList()
            ..sort((left, right) {
              if (_awaitingCollection(left) != _awaitingCollection(right)) {
                return _awaitingCollection(left) ? -1 : 1;
              }
              return '${left['reference']}'.compareTo('${right['reference']}');
            });
          _searched = true;
        });
      }
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _finish(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    Navigator.pop(context, true);
  }

  Future<void> _releaseOrder(ShopJson receipt) async {
    if (_releasing || !_awaitingCollection(receipt)) return;
    setState(() => _releasing = true);
    try {
      final yes = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Release these goods?'),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CollectionReviewDetails(
                  buyer: _receiptBuyer(receipt),
                  reference: '${receipt['reference']}',
                  lines: receipt['sale']?['lines'],
                ),
                const SizedBox(height: 16),
                ShopReviewSummary(
                  key: const ValueKey('shop-release-amount-summary'),
                  label: receipt['collectionAmount'] == null
                      ? 'Receipt total'
                      : 'Your items',
                  value: _money(
                    receipt['collectionAmount'] ??
                        receipt['sale']?['totalAmount'],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Sold by ${receipt['cashierName']}',
                  style: const TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Confirm the goods are physically ready before continuing.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirm release'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
      await widget.api.redeem(receipt);
      if (mounted) _finish('Items released and recorded.');
    } catch (e) {
      if (!mounted) return;
      if (e is ShopApiException && e.statusCode == 409) {
        await _find();
        if (!mounted) return;
        if (_matches.any(
          (row) =>
              row['reference'] == receipt['reference'] &&
              _alreadyCollected(row),
        )) {
          _finish('These goods have already been released.');
          return;
        }
      }
      _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _releasing = false);
    }
  }

  Future<void> _requestCancellation(ShopJson receipt) async {
    if (_releasing || !widget.canRequestCancellation(receipt)) return;
    setState(() => _releasing = true);
    try {
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _CancellationRequestDialog(
          api: widget.api,
          receipt: receipt,
          approvers: widget.approvers,
        ),
      );
      if (changed == true && mounted) {
        _finish('Cancellation request submitted.');
      }
    } finally {
      if (mounted) setState(() => _releasing = false);
    }
  }

  Future<void> _releaseReplacement(ShopJson row) async {
    if (_releasing) return;
    setState(() => _releasing = true);
    try {
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ReplacementReleaseDialog(api: widget.api, row: row),
      );
      if (changed == true && mounted) _finish('Replacement goods released.');
    } finally {
      if (mounted) setState(() => _releasing = false);
    }
  }

  String _collectionStatus(ShopJson receipt) => _awaitingCollection(receipt)
      ? 'Paid · Awaiting collection'
      : _alreadyCollected(receipt)
      ? 'Collected · Goods released'
      : _status(receipt['status']);

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_releasing,
    child: Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: 860,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Release goods',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final search = TextField(
                            key: const ValueKey('shop-release-search'),
                            enabled: !_releasing,
                            textInputAction: TextInputAction.search,
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              labelText: 'Token, receipt number or buyer name',
                            ),
                            onChanged: (value) => setState(() {
                              _query = value;
                              _matches = [];
                              _searched = false;
                            }),
                            onSubmitted: (_) => _find(),
                          );
                          final button = FilledButton.icon(
                            key: const ValueKey('shop-find-order'),
                            onPressed:
                                _searching ||
                                    _releasing ||
                                    _query.trim().length < 2
                                ? null
                                : _find,
                            icon: const Icon(Icons.search),
                            label: Text(_searching ? 'Finding…' : 'Find order'),
                          );
                          return constraints.maxWidth < 520
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    search,
                                    const SizedBox(height: 8),
                                    button,
                                  ],
                                )
                              : Row(
                                  children: [
                                    Expanded(child: search),
                                    const SizedBox(width: 10),
                                    SizedBox(height: 54, child: button),
                                  ],
                                );
                        },
                      ),
                      const SizedBox(height: 14),
                      if (_searching)
                        const LinearProgressIndicator()
                      else if (_matches.isEmpty)
                        _Empty(
                          _searched
                              ? (widget.replacements.isEmpty
                                    ? 'No collection order matches this search.'
                                    : 'For a replacement collection, select the replacement below and confirm its token.')
                              : 'Enter the buyer’s token, receipt number or name.',
                        )
                      else ...[
                        Text(
                          _matches.length == 1
                              ? '1 order found'
                              : '${_matches.length} orders found',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        _CollectionLookupList(
                          key: const ValueKey('shop-release-search-results'),
                          rows: _matches,
                          itemBuilder: (row) => _CollectionLookupRow(
                            key: ValueKey("shop-release-result-${row['id']}"),
                            buyer: _receiptBuyer(row),
                            reference: '${row['reference']}',
                            lines: row['sale']?['lines'],
                            status: _collectionStatus(row),
                            positiveStatus:
                                _awaitingCollection(row) ||
                                _alreadyCollected(row),
                            actions: [
                              if (_awaitingCollection(row))
                                FilledButton.icon(
                                  key: ValueKey(
                                    "shop-release-order-${row['id']}",
                                  ),
                                  onPressed: _releasing
                                      ? null
                                      : () => _releaseOrder(row),
                                  icon: const Icon(
                                    Icons.inventory_2_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Release'),
                                ),
                              if (widget.canRequestCancellation(row))
                                TextButton(
                                  onPressed: _releasing
                                      ? null
                                      : () => _requestCancellation(row),
                                  child: const Text('Request cancellation'),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (widget.replacements.isNotEmpty) ...[
                        const Divider(height: 32),
                        const Text(
                          'Replacement collections',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        _CollectionLookupList(
                          key: const ValueKey(
                            'shop-pending-replacements-table',
                          ),
                          rows: widget.replacements,
                          itemBuilder: (row) => _CollectionLookupRow(
                            buyer: '${row['buyerName']}',
                            reference: '${row['receiptReference']}',
                            lines: row['lines'],
                            status: 'Replacement awaiting collection',
                            positiveStatus: true,
                            actions: [
                              FilledButton(
                                key: ValueKey(
                                  "release-replacement-${row['id']}",
                                ),
                                onPressed: _releasing
                                    ? null
                                    : () => _releaseReplacement(row),
                                child: const Text('Release replacement'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _releasing ? null : () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CollectionLookupList extends StatefulWidget {
  const _CollectionLookupList({
    super.key,
    required this.rows,
    required this.itemBuilder,
  });

  final List<ShopJson> rows;
  final Widget Function(ShopJson) itemBuilder;

  @override
  State<_CollectionLookupList> createState() => _CollectionLookupListState();
}

class _CollectionLookupListState extends State<_CollectionLookupList> {
  static const _pageSize = 10;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final pageCount = (widget.rows.length / _pageSize).ceil();
    final page = _page.clamp(0, pageCount - 1);
    final start = page * _pageSize;
    final visible = widget.rows.skip(start).take(_pageSize).toList();
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < visible.length; index++) ...[
            if (index > 0) const Divider(height: 1, color: AppColors.border),
            widget.itemBuilder(visible[index]),
          ],
          if (pageCount > 1) ...[
            const Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    '${start + 1}–${start + visible.length} of ${widget.rows.length}',
                  ),
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: page > 0
                        ? () => setState(() => _page = page - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed: page + 1 < pageCount
                        ? () => setState(() => _page = page + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CollectionLookupRow extends StatelessWidget {
  const _CollectionLookupRow({
    super.key,
    required this.buyer,
    required this.reference,
    required this.lines,
    required this.status,
    required this.positiveStatus,
    required this.actions,
  });

  final String buyer;
  final String reference;
  final dynamic lines;
  final String status;
  final bool positiveStatus;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groupedLines = groupShopReceiptLines(_maps(lines));
    final buyerDetails = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          buyer,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(displayPublicIds(reference), style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: positiveStatus ? AppColors.greenSoft : AppColors.background,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Text(
              status,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: positiveStatus
                    ? theme.colorScheme.primary
                    : AppColors.text,
              ),
            ),
          ),
        ),
      ],
    );
    final items = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (groupedLines.isEmpty) const Text('No items'),
        for (final line in groupedLines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: ShopReviewText(
              value: '${line['quantity']}',
              suffix: ' × ${line['itemName']}',
              valueSize: 18,
            ),
          ),
      ],
    );
    final actionColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: actions,
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 620) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                buyerDetails,
                const SizedBox(height: 14),
                items,
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  actionColumn,
                ],
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: buyerDetails),
              const SizedBox(width: 20),
              Expanded(flex: 4, child: items),
              if (actions.isNotEmpty) ...[
                const SizedBox(width: 20),
                SizedBox(width: 180, child: actionColumn),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CollectionReviewDetails extends StatelessWidget {
  const _CollectionReviewDetails({
    required this.buyer,
    required this.reference,
    required this.lines,
  });

  final String buyer;
  final String reference;
  final dynamic lines;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        buyer,
        style: Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 2),
      Text(displayPublicIds(reference), style: const TextStyle(color: AppColors.muted)),
      const Divider(height: 24),
      for (final line in groupShopReceiptLines(_maps(lines)))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ShopReviewText(
            value: '${line['quantity']}',
            suffix: ' × ${line['itemName']}',
            valueSize: 24,
          ),
        ),
    ],
  );
}

class _RefundAmountSummary extends StatelessWidget {
  const _RefundAmountSummary({
    required this.label,
    required this.amount,
    this.status,
  });

  final String label;
  final dynamic amount;
  final Widget? status;

  @override
  Widget build(BuildContext context) => ShopReviewSummary(
    key: const ValueKey('shop-refund-amount-summary'),
    label: label,
    value: _money(amount),
    trailing: status,
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value, this.icon, this.color);
  final String label, value;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: 205,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(height: 12),
        Text(label, style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 4),
        Text(
          displayPublicIds(value),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.child,
    this.subtitle,
    this.action,
  });
  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                ],
              ),
            ),
            if (action != null) action!,
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

class _InventoryQuantityCard extends StatelessWidget {
  const _InventoryQuantityCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    width: 124,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFF3F7F6),
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
        const SizedBox(height: 5),
        Text(
          displayPublicIds(value),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

class _InventoryInfo extends StatelessWidget {
  const _InventoryInfo({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 190,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.muted,
            letterSpacing: .3,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          displayPublicIds(value),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title, message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 44, color: AppColors.muted),
        const SizedBox(height: 12),
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(message, textAlign: TextAlign.center),
        if (action != null) action!,
      ],
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 22),
    child: Center(
      child: Text(message, style: const TextStyle(color: AppColors.muted)),
    ),
  );
}

class _ShopStaffPermissionsDialog extends StatefulWidget {
  const _ShopStaffPermissionsDialog({
    required this.api,
    required this.staff,
    required this.roles,
    required this.canAssignManagers,
    this.initialStaff,
  });

  final ShopApiClient api;
  final List<ShopJson> staff;
  final List<ShopJson> roles;
  final bool canAssignManagers;
  final ShopJson? initialStaff;

  @override
  State<_ShopStaffPermissionsDialog> createState() =>
      _ShopStaffPermissionsDialogState();
}

class _ShopStaffPermissionsDialogState
    extends State<_ShopStaffPermissionsDialog> {
  final _search = TextEditingController();
  ShopJson? _person;
  Set<String> _original = {};
  Set<String> _permissions = {};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialStaff != null) _selectStaff(widget.initialStaff!);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _selectStaff(ShopJson person) {
    _person = person;
    _original = {
      for (final role in widget.roles)
        if (role['userId'] == person['id'] &&
            role['active'] != false &&
            _shopPermissionCodes.contains(role['roleCode']))
          '${role['roleCode']}',
    };
    _permissions = {..._original};
    _error = null;
  }

  List<ShopJson> get _matches {
    final query = _search.text.trim().toLowerCase();
    if (query.length < 2) return [];
    return widget.staff.where((person) {
      final searchable = [
        person['name'],
        person['username'],
        person['schoolRole'],
      ].whereType<Object>().join(' ').toLowerCase();
      return searchable.contains(query);
    }).toList()..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
  }

  String get _sellerMode => _permissions.contains('SELLER')
      ? 'SELLER'
      : _permissions.contains('STOCK_HOLDER')
      ? 'STOCK_HOLDER'
      : 'NONE';

  void _setPermission(String permission, bool enabled) => setState(() {
    if (enabled) {
      _permissions.add(permission);
    } else {
      _permissions.remove(permission);
    }
    _error = null;
  });

  List<ShopJson> get _changes {
    final person = _person;
    if (person == null) return [];
    return [
      for (final role in _shopPermissionCodes)
        if (_original.contains(role) && !_permissions.contains(role))
          {'userId': person['id'], 'roleCode': role, 'active': false},
      for (final role in _shopPermissionCodes)
        if (!_original.contains(role) && _permissions.contains(role))
          {'userId': person['id'], 'roleCode': role, 'active': true},
    ];
  }

  Future<void> _save() async {
    final changes = _changes;
    if (_saving || changes.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.saveRoles(changes);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _staffPicker() {
    final matches = _matches;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('shop-staff-picker-search'),
          controller: _search,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Find staff by name, username or role',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 12),
        if (_search.text.trim().length < 2)
          const _Empty('Type at least two characters to find a staff member.')
        else if (matches.isEmpty)
          const _Empty('No active staff match your search.')
        else
          SizedBox(
            height: (matches.length * 75.0).clamp(75.0, 320.0),
            child: ListView.separated(
              primary: false,
              itemCount: matches.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final person = matches[index];
                return ListTile(
                  key: ValueKey('shop-staff-picker-result-${person['id']}'),
                  leading: const Icon(Icons.person_outline),
                  title: Text(
                    '${person['name']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    [
                      if (person['schoolRole'] != null)
                        _status(person['schoolRole']),
                      if ('${person['username'] ?? ''}'.isNotEmpty)
                        '${person['username']}',
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(() => _selectStaff(person)),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _permissionFields(ShopJson person) {
    final builtInManager = _managementFromSchoolRole(person);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${person['name']}',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
        ),
        if (person['schoolRole'] != null)
          Text(
            _status(person['schoolRole']),
            style: const TextStyle(color: AppColors.muted),
          ),
        if (widget.initialStaff == null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _person = null;
                      _search.clear();
                    }),
              child: const Text('Choose a different staff member'),
            ),
          ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: const ValueKey('shop-staff-seller-mode'),
          value: _sellerMode,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Seller access'),
          items: const [
            DropdownMenuItem(value: 'NONE', child: Text('None')),
            DropdownMenuItem(
              value: 'STOCK_HOLDER',
              child: Text('Release only'),
            ),
            DropdownMenuItem(value: 'SELLER', child: Text('Sell and release')),
          ],
          onChanged: _saving
              ? null
              : (value) => setState(() {
                  _permissions.removeAll(['SELLER', 'STOCK_HOLDER']);
                  if (value != null && value != 'NONE') _permissions.add(value);
                  _error = null;
                }),
        ),
        const SizedBox(height: 6),
        Text(switch (_sellerMode) {
          'SELLER' => 'Receive stock, sell and release your own items.',
          'STOCK_HOLDER' => 'Receive assigned stock and release paid orders.',
          _ => 'No assigned stock or personal selling access.',
        }, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
        const Divider(height: 24),
        CheckboxListTile(
          key: const ValueKey('shop-staff-cashier-permission'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text(
            'Cashier',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: const Text(
            'Receive payments for stock held by any seller.',
          ),
          value: _permissions.contains('CASHIER'),
          onChanged: _saving
              ? null
              : (value) => _setPermission('CASHIER', value == true),
        ),
        const Divider(height: 16),
        CheckboxListTile(
          key: const ValueKey('shop-staff-manager-permission'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text(
            'Office manager',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            builtInManager
                ? 'Granted by the school role.'
                : !widget.canAssignManagers
                ? 'Only school administrators and bursars can change this permission.'
                : 'Manage inventory, shop staff, reconciliation and reports.',
          ),
          value: builtInManager || _permissions.contains('SHOP_MANAGER'),
          onChanged: _saving || builtInManager || !widget.canAssignManagers
              ? null
              : (value) => _setPermission('SHOP_MANAGER', value == true),
        ),
        if (_changes.any((change) => change['active'] == false)) ...[
          const SizedBox(height: 12),
          const Text(
            'Removing a permission preserves existing stock custody, payment records and activity for settlement.',
            style: TextStyle(color: AppColors.muted),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: AppColors.red)),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(_person == null ? 'Add shop staff' : 'Edit shop permissions'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: _person == null ? _staffPicker() : _permissionFields(_person!),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('shop-save-staff-permissions'),
          onPressed: _saving || _changes.isEmpty ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save permissions'),
        ),
      ],
    ),
  );
}

class _SellerScopeDialog extends StatefulWidget {
  const _SellerScopeDialog({
    required this.sellers,
    required this.selectedSellerId,
  });

  final List<ShopJson> sellers;
  final int? selectedSellerId;

  @override
  State<_SellerScopeDialog> createState() => _SellerScopeDialogState();
}

class _SellerScopeDialogState extends State<_SellerScopeDialog> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final matches = widget.sellers.where((seller) {
      if (query.isEmpty) return true;
      return [
        seller['name'],
        seller['username'],
        seller['schoolRole'],
      ].whereType<Object>().join(' ').toLowerCase().contains(query);
    }).toList();
    return AlertDialog(
      title: const Text('Choose shop staff activity'),
      content: SizedBox(
        width: 520,
        height: 450,
        child: Column(
          children: [
            TextField(
              key: const ValueKey('shop-seller-scope-search'),
              controller: _search,
              autofocus: true,
              onChanged: (value) => setState(() => _query = value),
              decoration: const InputDecoration(
                labelText: 'Search shop staff',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                children: [
                  if (query.isEmpty)
                    ListTile(
                      key: const ValueKey('shop-scope-all-sellers'),
                      selected: widget.selectedSellerId == null,
                      leading: const Icon(Icons.groups_outlined),
                      title: const Text(
                        'All shop staff',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: const Text('Show the whole school shop'),
                      onTap: () => Navigator.pop(context, -1),
                    ),
                  for (final seller in matches)
                    ListTile(
                      key: ValueKey('shop-scope-seller-${seller['userId']}'),
                      selected: widget.selectedSellerId == seller['userId'],
                      leading: CircleAvatar(
                        child: Text(
                          '${seller['name']}'.trim().isEmpty
                              ? '?'
                              : '${seller['name']}'.trim()[0].toUpperCase(),
                        ),
                      ),
                      title: Text(
                        '${seller['name']}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${seller['active'] == true ? _shopPermissionLabels(seller).join(' · ') : 'Inactive shop permissions'}${seller['schoolRole'] == null ? '' : ' · ${_status(seller['schoolRole'])}'}',
                      ),
                      onTap: () => Navigator.pop(context, seller['userId']),
                    ),
                  if (matches.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('No shop staff match this search.'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _SellerProfileDialog extends StatelessWidget {
  const _SellerProfileDialog({
    required this.seller,
    required this.report,
    required this.auditEvents,
    required this.onShowOnlySeller,
  });

  final ShopJson seller;
  final ShopJson report;
  final List<ShopJson> auditEvents;
  final VoidCallback onShowOnlySeller;

  Widget _metric(String label, String value, IconData icon) => Container(
    width: 180,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF3F7F6),
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: AppColors.green, size: 20),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 3),
        Text(
          displayPublicIds(value),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
        ),
      ],
    ),
  );

  Widget _section(String title, String subtitle, List<Widget> children) => Card(
    margin: const EdgeInsets.only(top: 14),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          Text(subtitle, style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final name = '${seller['name']}';
    final sales = _maps(
      report['accountingSales'],
    ).where((row) => row['seller'] == name).toList();
    final stock = _maps(
      report['staffStock'],
    ).where((row) => row['staff'] == name).toList();
    final reconciliations = _maps(
      report['reconciliations'],
    ).where((row) => row['seller'] == name).toList();
    final remittances = _maps(report['remittances'])
        .where((row) => row['sender'] == name || row['recipient'] == name)
        .toList();
    final cash = _maps(
      report['cashHeld'],
    ).where((row) => row['person'] == name).toList();
    final receiptReferences = sales.map((row) => row['reference']).toSet();
    final returns = _maps(
      report['returns'],
    ).where((row) => receiptReferences.contains(row['receipt'])).toList();
    final audit = auditEvents
        .where(
          (row) =>
              row['actorId'] == seller['userId'] || row['actorName'] == name,
        )
        .take(10)
        .toList();
    final netSales = sales.fold<num>(
      0,
      (sum, row) => sum + (row['net'] as num? ?? 0),
    );
    final unitsSold = sales.fold<num>(
      0,
      (sum, row) => sum + (row['units'] as num? ?? 0),
    );
    final unitsHeld = stock.fold<num>(
      0,
      (sum, row) => sum + (row['held'] as num? ?? 0),
    );
    final cashHeld = cash.fold<num>(
      0,
      (sum, row) => sum + (row['amount'] as num? ?? 0),
    );
    final period =
        '${_dateLabel(report['from'])} to ${_dateLabel(report['to'])}';

    return AlertDialog(
      title: Row(
        children: [
          CircleAvatar(
            backgroundColor: const Color(0xFFE7F4F1),
            foregroundColor: AppColors.green,
            child: Text(name.trim().isEmpty ? '?' : name.trim()[0]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name),
                Text(
                  '${seller['active'] == true ? _shopPermissionLabels(seller).join(' · ') : 'Inactive shop permissions'} · $period',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 860,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _metric(
                    'Net sales',
                    _money(netSales),
                    Icons.payments_outlined,
                  ),
                  _metric(
                    'Units sold',
                    '${unitsSold.toInt()}',
                    Icons.sell_outlined,
                  ),
                  _metric(
                    'Stock held',
                    '${unitsHeld.toInt()}',
                    Icons.inventory_2_outlined,
                  ),
                  _metric(
                    'Cash held',
                    _money(cashHeld),
                    Icons.account_balance_wallet_outlined,
                  ),
                ],
              ),
              _section(
                'Current stock responsibility',
                'Items currently recorded in this seller’s custody.',
                stock.isEmpty
                    ? [const Text('No stock is currently held.')]
                    : stock
                          .map(
                            (row) => ListTile(
                              dense: true,
                              title: Text('${row['item']}'),
                              subtitle: Text(
                                '${row['available']} available · ${row['reserved']} reserved',
                              ),
                              trailing: Text('${row['held']} held'),
                            ),
                          )
                          .toList(),
              ),
              _section(
                'Sales and collections',
                'Sales personally recorded by this seller during $period.',
                sales.isEmpty
                    ? [const Text('No sales were recorded in this period.')]
                    : sales
                          .take(10)
                          .map(
                            (row) => ListTile(
                              dense: true,
                              title: Text(
                                displayPublicIds(
                                  '${row['reference']} · ${row['buyer']}',
                                ),
                              ),
                              subtitle: Text(
                                '${_dateLabel(row['createdAt'])} · ${_status(row['paymentMethod'])} · ${_status(row['status'])}',
                              ),
                              trailing: Text(_money(row['net'])),
                            ),
                          )
                          .toList(),
              ),
              _section(
                'Cash remittances and reconciliation',
                'Cash custody transfers and confirmed count results.',
                [
                  if (remittances.isEmpty && reconciliations.isEmpty)
                    const Text('No remittance or reconciliation activity.'),
                  for (final row in remittances.take(6))
                    ListTile(
                      dense: true,
                      title: Text(
                        displayPublicIds(
                          '${row['reference']} · ${row['sender']} to ${row['recipient']}',
                        ),
                      ),
                      subtitle: Text(_status(row['status'])),
                      trailing: Text(_money(row['amount'])),
                    ),
                  for (final row in reconciliations.take(6))
                    ListTile(
                      dense: true,
                      title: Text(
                        displayPublicIds(
                          'Reconciliation ${row['publicId'] ?? '#${row['id']}'}',
                        ),
                      ),
                      subtitle: Text(
                        '${_dateLabel(row['cutoff'])} · ${_status(row['status'])}',
                      ),
                      trailing: Text(
                        'Cash ${_money(row['cashVariance'])} · Stock ${row['stockVarianceUnits']}',
                      ),
                    ),
                ],
              ),
              _section(
                'Returns and audit activity',
                'Returns linked to this seller’s receipts and recent actions they performed.',
                [
                  if (returns.isEmpty && audit.isEmpty)
                    const Text('No related return or audit activity.'),
                  for (final row in returns.take(5))
                    ListTile(
                      dense: true,
                      title: Text('${row['receipt']} · ${row['buyer']}'),
                      subtitle: Text(_status(row['status'])),
                      trailing: Text(_money(row['refund'])),
                    ),
                  for (final row in audit)
                    ListTile(
                      dense: true,
                      title: Text(
                        '${_status(row['action'])} · ${_status(row['entityType'])}',
                      ),
                      subtitle: Text('${row['details'] ?? ''}'),
                      trailing: Text(_dateLabel(row['occurredAt'])),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          key: const ValueKey('shop-filter-to-seller'),
          onPressed: onShowOnlySeller,
          icon: const Icon(Icons.manage_search_outlined),
          label: const Text('Show only this staff member'),
        ),
      ],
    );
  }
}

class _ShopTableColumn<T> {
  const _ShopTableColumn({
    required this.label,
    required this.cell,
    this.sortValue,
    this.numeric = false,
  });

  final String label;
  final Widget Function(T row) cell;
  final Object? Function(T row)? sortValue;
  final bool numeric;
}

class _ModernShopTable<T> extends StatefulWidget {
  const _ModernShopTable({
    required this.tableKey,
    required this.rows,
    required this.columns,
    this.initialSortColumn = 0,
    this.initialSortAscending = true,
    this.rowKey,
    this.onRowTap,
    this.pinFirst,
    this.showHorizontalScrollbar = false,
  });

  final String tableKey;
  final List<T> rows;
  final List<_ShopTableColumn<T>> columns;
  final int initialSortColumn;
  final bool initialSortAscending;
  final Object Function(T row)? rowKey;
  final ValueChanged<T>? onRowTap;
  final bool Function(T row)? pinFirst;
  final bool showHorizontalScrollbar;

  @override
  State<_ModernShopTable<T>> createState() => _ModernShopTableState<T>();
}

class _ModernShopTableState<T> extends State<_ModernShopTable<T>> {
  late int _sortColumn;
  late bool _sortAscending;
  final ScrollController _horizontalController = ScrollController(
    keepScrollOffset: false,
  );
  int _page = 0;
  int _rowsPerPage = 10;

  @override
  void initState() {
    super.initState();
    _sortColumn = widget.initialSortColumn;
    _sortAscending = widget.initialSortAscending;
  }

  @override
  void didUpdateWidget(covariant _ModernShopTable<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tableKey == widget.tableKey) return;
    _sortColumn = widget.initialSortColumn;
    _sortAscending = widget.initialSortAscending;
    _page = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_horizontalController.hasClients) {
        _horizontalController.jumpTo(0);
      }
    });
  }

  @override
  void dispose() {
    _horizontalController.dispose();
    super.dispose();
  }

  int _compareValues(Object? left, Object? right) {
    if (left == null && right == null) return 0;
    if (left == null) return -1;
    if (right == null) return 1;
    if (left is num && right is num) {
      return left.toDouble().compareTo(right.toDouble());
    }
    if (left is DateTime && right is DateTime) return left.compareTo(right);
    return left.toString().toLowerCase().compareTo(
      right.toString().toLowerCase(),
    );
  }

  List<T> get _sortedRows {
    final rows = [...widget.rows];
    final value = widget.columns[_sortColumn].sortValue;
    final pinFirst = widget.pinFirst;
    if (value == null && pinFirst == null) return rows;
    rows.sort((left, right) {
      if (pinFirst != null && pinFirst(left) != pinFirst(right)) {
        return pinFirst(left) ? -1 : 1;
      }
      if (value == null) return 0;
      final result = _compareValues(value(left), value(right));
      return _sortAscending ? result : -result;
    });
    return rows;
  }

  void _sort(int column, bool ascending) {
    if (widget.columns[column].sortValue == null) return;
    setState(() {
      _sortColumn = column;
      _sortAscending = ascending;
      _page = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = _sortedRows;
    final pageCount = (rows.length / _rowsPerPage).ceil().clamp(1, 999);
    final page = _page.clamp(0, pageCount - 1);
    final start = page * _rowsPerPage;
    final visible = rows.skip(start).take(_rowsPerPage).toList();
    final activeSortColumn = widget.columns[_sortColumn].sortValue == null
        ? null
        : _sortColumn;

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final table = SingleChildScrollView(
              key: PageStorageKey('${widget.tableKey}-horizontal-scroll'),
              controller: _horizontalController,
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: DataTable(
                  key: ValueKey(widget.tableKey),
                  showCheckboxColumn: false,
                  sortColumnIndex: activeSortColumn,
                  sortAscending: _sortAscending,
                  headingRowHeight: 48,
                  dataRowMinHeight: 54,
                  dataRowMaxHeight: 62,
                  horizontalMargin: 18,
                  columnSpacing: 28,
                  dividerThickness: .6,
                  headingRowColor: const WidgetStatePropertyAll(
                    Color(0xFFF3F7F6),
                  ),
                  headingTextStyle: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                    letterSpacing: .35,
                  ),
                  columns: widget.columns.asMap().entries.map((entry) {
                    final index = entry.key;
                    final column = entry.value;
                    return DataColumn(
                      numeric: column.numeric,
                      tooltip: column.sortValue == null
                          ? null
                          : 'Sort by ${column.label.toLowerCase()}',
                      onSort: column.sortValue == null ? null : _sort,
                      label: Row(
                        key: ValueKey(
                          '${widget.tableKey}-sort-${column.label.toLowerCase()}',
                        ),
                        children: [
                          Text(column.label.toUpperCase()),
                          if (column.sortValue != null &&
                              activeSortColumn != index) ...[
                            const SizedBox(width: 3),
                            const Icon(
                              Icons.unfold_more_rounded,
                              size: 14,
                              color: AppColors.muted,
                            ),
                          ],
                        ],
                      ),
                    );
                  }).toList(),
                  rows: visible.map((row) {
                    final onTap = widget.onRowTap == null
                        ? null
                        : () => widget.onRowTap!(row);
                    return DataRow(
                      key: widget.rowKey == null
                          ? null
                          : ValueKey(widget.rowKey!(row)),
                      cells: widget.columns
                          .map(
                            (column) =>
                                DataCell(column.cell(row), onTap: onTap),
                          )
                          .toList(),
                    );
                  }).toList(),
                ),
              ),
            );
            return widget.showHorizontalScrollbar
                ? Scrollbar(
                    controller: _horizontalController,
                    thumbVisibility: true,
                    scrollbarOrientation: ScrollbarOrientation.bottom,
                    child: table,
                  )
                : table;
          },
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              const Text('Rows:'),
              const SizedBox(width: 8),
              DropdownButton<int>(
                value: _rowsPerPage,
                items: const [5, 10, 20]
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text('$value')),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  _rowsPerPage = value ?? 10;
                  _page = 0;
                }),
              ),
              const SizedBox(width: 18),
              Text(
                rows.isEmpty
                    ? '0 of 0'
                    : '${start + 1}-${start + visible.length} of ${rows.length}',
              ),
              IconButton(
                tooltip: 'Previous page',
                onPressed: page > 0 ? () => setState(() => _page--) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: page + 1 < pageCount
                    ? () => setState(() => _page++)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

List<ShopJson> _maps(dynamic value) => (value as List? ?? [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();
String _money(dynamic value) {
  final n = value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  return 'GHS ${n.toStringAsFixed(2)}';
}

DateTime? _shopDate(dynamic value) {
  if (value is List && value.length >= 3) {
    return DateTime(
      (value[0] as num).toInt(),
      (value[1] as num).toInt(),
      (value[2] as num).toInt(),
      value.length > 3 ? (value[3] as num).toInt() : 0,
      value.length > 4 ? (value[4] as num).toInt() : 0,
      value.length > 5 ? (value[5] as num).toInt() : 0,
      value.length > 6 ? ((value[6] as num).toInt() ~/ 1000000) : 0,
    );
  }
  return DateTime.tryParse('$value');
}

DateTime _dateValue(dynamic value) => _shopDate(value) ?? DateTime(1970);

String _dateOnly(dynamic value) {
  final date = _dateValue(value);
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}

const _shortMonths = [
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

String _dateLabel(dynamic value) {
  final date = _shopDate(value);
  if (date == null) return 'Not recorded';
  return '${date.day.toString().padLeft(2, '0')} ${_shortMonths[date.month - 1]} ${date.year}';
}

String _timeLabel(dynamic value) {
  final date = _shopDate(value);
  if (date == null) return '';
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final period = date.hour < 12 ? 'AM' : 'PM';
  return '$hour:${date.minute.toString().padLeft(2, '0')} $period';
}

String _status(dynamic value) {
  final raw = '${value ?? ''}';
  final refundLabel = shopRefundStatusLabel(raw);
  if (refundLabel != null) return refundLabel;
  if (raw == 'PENDING_ACCEPTANCE') return 'Awaiting recipient confirmation';
  if (raw == 'PENDING_RECEIPT') return 'Awaiting store receipt';
  return raw
      .toLowerCase()
      .replaceAll('_', ' ')
      .split(' ')
      .map((p) => p.isEmpty ? p : '${p[0].toUpperCase()}${p.substring(1)}')
      .join(' ');
}

String _stockSourceLabel(dynamic value) => switch ('$value') {
  'NOT_RECORDED' => 'Source not recorded',
  'SCHOOL_TRANSFER' => 'School transfer',
  'DONATION' => 'Donation',
  'OPENING_STOCK' => 'Opening stock',
  'OTHER' => 'Other source',
  _ => 'Purchased elsewhere',
};
String? _stockSourceName(ShopJson entry) {
  final value = '${entry['sourceName'] ?? entry['supplier'] ?? ''}'.trim();
  return value.isEmpty || value == 'Not recorded' || value == 'Not specified'
      ? null
      : value;
}

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({
    required this.api,
    required this.contextData,
    this.item,
    this.onSaved,
  });
  final ShopApiClient api;
  final ShopJson contextData;
  final ShopJson? item;
  final ValueChanged<ShopJson>? onSaved;
  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name,
      _otherCategory,
      _sku,
      _variant,
      _threshold;
  String? _category;
  String? _skuError;
  String _codeMethod = 'AUTO';
  String _unit = 'piece';
  bool _active = true, _saving = false;

  List<String> get _categoryOptions =>
      (widget.contextData['categories'] as List? ?? [])
          .map((value) => '$value'.trim())
          .where(
            (value) =>
                value.isNotEmpty &&
                value.toLowerCase() != 'other' &&
                value.toLowerCase() != 'other / add new category' &&
                value != '__OTHER__',
          )
          .toSet()
          .toList();

  @override
  void initState() {
    super.initState();
    final i = widget.item ?? {};
    final categories = _categoryOptions.toSet();
    final existingCategory = '${i['category'] ?? ''}'.trim();
    _name = TextEditingController(text: '${i['name'] ?? ''}');
    _category = existingCategory.isEmpty
        ? null
        : categories.contains(existingCategory)
        ? existingCategory
        : '__OTHER__';
    _otherCategory = TextEditingController(
      text: _category == '__OTHER__' ? existingCategory : '',
    );
    _sku = TextEditingController(text: '${i['sku'] ?? ''}');
    _codeMethod = widget.item == null ? 'AUTO' : 'MANUAL';
    _sku.addListener(_clearSkuError);
    _variant = TextEditingController(text: '${i['variantLabel'] ?? ''}');
    _threshold = TextEditingController(text: '${i['lowStockThreshold'] ?? 5}');
    _unit = '${i['unitOfMeasure'] ?? 'piece'}';
    _active = i['active'] != false;
  }

  @override
  void dispose() {
    _sku.removeListener(_clearSkuError);
    for (final c in [_name, _otherCategory, _sku, _variant, _threshold]) {
      c.dispose();
    }
    super.dispose();
  }

  void _clearSkuError() {
    if (_skuError != null && mounted) setState(() => _skuError = null);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final savedItem = await widget.api.saveItem({
        'name': _name.text.trim(),
        'category': _category == '__OTHER__'
            ? _otherCategory.text.trim()
            : _category,
        'sku': _codeMethod == 'AUTO' ? '' : _sku.text.trim(),
        'unitOfMeasure': _unit,
        'variantLabel': _variant.text.trim().isEmpty
            ? null
            : _variant.text.trim(),
        'lowStockThreshold': int.parse(_threshold.text),
        'active': _active,
        'version': widget.item?['version'],
      }, id: widget.item?['id'] as int?);
      widget.onSaved?.call(savedItem);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        final duplicateCode =
            e is ShopApiException &&
            e.statusCode == 409 &&
            (e.message.toLowerCase().contains('sku') ||
                e.message.toLowerCase().contains('item code')) &&
            e.message.toLowerCase().contains('used');
        if (duplicateCode) {
          setState(
            () => _skuError =
                'This item code is already in use. Enter another code or choose Auto-generate.',
          );
        } else {
          _errorSnack(context, e);
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.item == null ? 'Add item type' : 'Edit item type'),
    content: SizedBox(
      width: 620,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.item == null) ...[
                const _MessageCard(
                  icon: Icons.category_outlined,
                  title: 'Reusable item definition',
                  message:
                      'Define the name, category and unit here. Enter quantity, unit cost and unit selling price when stock is added.',
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                key: const ValueKey('item-type-name'),
                controller: _name,
                decoration: const InputDecoration(labelText: 'Item name'),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: _required,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('item-type-category'),
                      value: _category,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: [
                        ..._categoryOptions.map(
                          (value) => DropdownMenuItem<String>(
                            value: value,
                            child: Text(displayPublicIds(value)),
                          ),
                        ),
                        const DropdownMenuItem<String>(
                          value: '__OTHER__',
                          child: Text('Other / Add new category'),
                        ),
                      ],
                      onChanged: (value) => setState(() => _category = value),
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      validator: (value) =>
                          value == null ? 'Select a category' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('item-type-code-method'),
                      value: _codeMethod,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Item code method',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'AUTO',
                          child: Text('Auto-generate'),
                        ),
                        DropdownMenuItem(
                          value: 'MANUAL',
                          child: Text('Enter item code'),
                        ),
                      ],
                      onChanged: (value) => setState(() {
                        _codeMethod = value ?? 'AUTO';
                        _skuError = null;
                      }),
                    ),
                  ),
                ],
              ),
              if (_codeMethod == 'AUTO') ...[
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'A unique item code will be created when you save.',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('item-type-code'),
                  controller: _sku,
                  decoration: InputDecoration(
                    labelText: 'Item code',
                    hintText: 'Enter a unique code, e.g. EXB-80',
                    errorText: _skuError,
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) => _skuError ?? _required(value),
                ),
              ],
              if (_category == '__OTHER__') ...[
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('item-type-other-category'),
                  controller: _otherCategory,
                  decoration: const InputDecoration(
                    labelText: 'New category name',
                    hintText: 'Type the category name',
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: _required,
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value:
                          (widget.contextData['units'] as List? ?? []).contains(
                            _unit,
                          )
                          ? _unit
                          : 'piece',
                      decoration: const InputDecoration(labelText: 'Unit'),
                      items:
                          (widget.contextData['units'] as List? ??
                                  const ['piece'])
                              .cast<String>()
                              .map(
                                (v) =>
                                    DropdownMenuItem(value: v, child: Text(v)),
                              )
                              .toList(),
                      onChanged: (v) => setState(() => _unit = v!),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _variant,
                      decoration: const InputDecoration(
                        labelText: 'Variant (optional)',
                        hintText: 'e.g. Size 10, Blue',
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.item != null) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Current available quantity: ${widget.item!['availableQuantity']} ${widget.item!['unitOfMeasure']}\nUse Add stock to increase quantity so every stock receipt remains audited.',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _threshold,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Low-stock alert'),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: _wholeNumberValidator,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Save item type'),
      ),
    ],
  );
}

class _SellingPriceDialog extends StatefulWidget {
  const _SellingPriceDialog({required this.api, required this.item});

  final ShopApiClient api;
  final ShopJson item;

  @override
  State<_SellingPriceDialog> createState() => _SellingPriceDialogState();
}

class _SellingPriceDialogState extends State<_SellingPriceDialog> {
  final _form = GlobalKey<FormState>();
  final _price = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.changeSellingPrice(widget.item['id'] as int, {
        'sellingPrice': double.parse(_price.text.trim()),
        'version': widget.item['version'],
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Change selling price'),
    scrollable: true,
    content: SizedBox(
      width: 460,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.item['displayName'] ?? widget.item['name']}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            ShopReviewText(
              prefix: 'Current selling price: ',
              value: _money(widget.item['sellingPrice']),
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const ValueKey('shop-new-selling-price'),
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'New selling price (GHS)',
              ),
              autofocus: true,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (value) {
                final error = _positiveMoneyValidator(value);
                if (error != null) return error;
                if (double.tryParse(value!.trim()) ==
                    widget.item['sellingPrice']) {
                  return 'Enter a different selling price';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            const Text(
              'The new price applies to future sales of all unsold stock, including stock held by sellers. Paid orders keep their recorded prices.',
              style: TextStyle(color: AppColors.muted),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: AppColors.red)),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('shop-confirm-price-change'),
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Confirm price change'),
      ),
    ],
  );
}

class _PurchaseLineDraft {
  _PurchaseLineDraft();
  int? itemId;
  String selectedItemLabel = '';
  bool canSetSellingPrice = false;
  final itemSearch = TextEditingController();
  final quantity = TextEditingController(text: '1');
  final cost = TextEditingController();
  final selling = TextEditingController();
  void dispose() {
    itemSearch.dispose();
    quantity.dispose();
    cost.dispose();
    selling.dispose();
  }
}

class _PurchaseDialog extends StatefulWidget {
  const _PurchaseDialog({
    required this.api,
    required this.items,
    required this.contextData,
  });
  final ShopApiClient api;
  final List<ShopJson> items;
  final ShopJson contextData;
  @override
  State<_PurchaseDialog> createState() => _PurchaseDialogState();
}

class _PurchaseDialogState extends State<_PurchaseDialog> {
  final _form = GlobalKey<FormState>();
  final _sourceReference = TextEditingController(),
      _notes = TextEditingController();
  final List<_PurchaseLineDraft> _lines = [_PurchaseLineDraft()];
  DateTime _date = DateTime.now();
  bool _saving = false;
  @override
  void dispose() {
    _sourceReference.dispose();
    _notes.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ids = _lines.map((l) => l.itemId).toList();
    if (ids.toSet().length != ids.length) {
      _errorSnack(context, 'Each item can appear only once.');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.api.recordStock({
        'sourceReference': _sourceReference.text.trim(),
        'receivedDate': _ymd(_date),
        'notes': _notes.text.trim(),
        'lines': _lines
            .map(
              (l) => {
                'itemId': l.itemId,
                'quantity': int.parse(l.quantity.text),
                'unitCost': double.parse(l.cost.text),
                'sellingPrice': double.parse(l.selling.text),
              },
            )
            .toList(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _lineIncompleteMessage(_PurchaseLineDraft line) {
    final hasSelection = line.itemId != null;
    final selectedSuggestion =
        line.itemSearch.text.trim() == line.selectedItemLabel;
    if (!hasSelection || !selectedSuggestion) return 'choose an item';
    if (_positiveWholeNumberValidator(line.quantity.text) != null) {
      return 'enter the quantity received';
    }
    if (_moneyValidator(line.cost.text) != null) {
      return 'enter the unit cost price';
    }
    if (_positiveMoneyValidator(line.selling.text) != null) {
      return 'enter the unit selling price';
    }
    return null;
  }

  void _addAnotherItem() {
    final current = _lines.last;
    final missing = _lineIncompleteMessage(current);
    if (missing != null) {
      _form.currentState?.validate();
      _errorSnack(
        context,
        'Complete this item before adding another: $missing.',
      );
      return;
    }
    if (_lines
        .take(_lines.length - 1)
        .any((line) => line.itemId == current.itemId)) {
      _errorSnack(
        context,
        'This item is already included in this stock entry.',
      );
      return;
    }
    setState(() => _lines.add(_PurchaseLineDraft()));
  }

  String _itemPickerLabel(ShopJson item) {
    final displayName = '${item['displayName'] ?? item['name'] ?? ''}'.trim();
    return '$displayName · ${item['sku']} · ${item['category']}';
  }

  void _setPurchaseItem(_PurchaseLineDraft line, ShopJson item) {
    final label = _itemPickerLabel(item);
    final price = item['sellingPrice'] as num? ?? 0;
    final stock = (item['totalOnHand'] ?? item['centralQuantity']) as num? ?? 0;
    line.itemId = item['id'] as int;
    line.selectedItemLabel = label;
    line.itemSearch.text = label;
    line.cost.clear();
    line.canSetSellingPrice =
        price == 0 && stock == 0 && item['hasStockHistory'] != true;
    line.selling.text = price > 0 ? price.toStringAsFixed(2) : '';
  }

  Future<void> _createAndSelectItem(
    int index,
    FormFieldState<int> field,
  ) async {
    final line = _lines[index];
    field.didChange(null);
    setState(() {
      line.itemId = null;
      line.selectedItemLabel = '';
      line.itemSearch.clear();
      line.canSetSellingPrice = false;
      line.selling.clear();
    });

    ShopJson? createdItem;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ItemDialog(
        api: widget.api,
        contextData: widget.contextData,
        onSaved: (item) => createdItem = item,
      ),
    );
    if (!mounted || createdItem == null) return;

    final item = createdItem!;
    widget.items.removeWhere((existing) => existing['id'] == item['id']);
    widget.items.add(item);
    setState(() {
      _setPurchaseItem(line, item);
    });
    field.didChange(line.itemId);
  }

  Widget _purchaseItemPicker(int index) => FormField<int>(
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: (_) {
      final line = _lines[index];
      final hasSelection = line.itemId != null;
      final selectedSuggestion =
          line.itemSearch.text.trim() == line.selectedItemLabel;
      return hasSelection && selectedSuggestion
          ? null
          : 'Select an existing item or choose Add a new item';
    },
    builder: (field) => DropdownMenu<int>(
      key: ValueKey('purchase-item-search-$index'),
      controller: _lines[index].itemSearch,
      expandedInsets: EdgeInsets.zero,
      menuHeight: 320,
      enableFilter: true,
      enableSearch: true,
      requestFocusOnTap: true,
      filterCallback: (entries, filter) {
        final query = filter.trim().toLowerCase();
        final addNew = entries.where((entry) => entry.value == -1).toList();
        if (query.length < 2) return addNew;
        return [
          ...addNew,
          ...entries
              .where(
                (entry) =>
                    entry.value != -1 &&
                    entry.label.toLowerCase().contains(query),
              )
              .take(15),
        ];
      },
      label: const Text('Select item'),
      hintText: 'Search by name or item code, then select a result',
      errorText: field.errorText,
      initialSelection: _lines[index].itemId,
      dropdownMenuEntries: [
        const DropdownMenuEntry(
          value: -1,
          label: '＋ Add a new item',
          leadingIcon: Icon(Icons.add),
        ),
        ...widget.items
            .where((i) => i['active'] == true)
            .map(
              (i) => DropdownMenuEntry(
                value: i['id'] as int,
                label: _itemPickerLabel(i),
                leadingIcon: const Icon(Icons.inventory_2_outlined),
              ),
            ),
      ],
      onSelected: (value) {
        if (value == -1) {
          _createAndSelectItem(index, field);
          return;
        }
        field.didChange(value);
        setState(() {
          final line = _lines[index];
          line.itemId = value;
          if (value != null) {
            final item = widget.items.firstWhere((x) => x['id'] == value);
            _setPurchaseItem(line, item);
          } else {
            line.canSetSellingPrice = false;
            line.selling.clear();
          }
        });
      },
    ),
  );

  Widget _purchaseQuantityField(int index) => TextFormField(
    key: ValueKey('purchase-quantity-$index'),
    controller: _lines[index].quantity,
    keyboardType: TextInputType.number,
    decoration: const InputDecoration(labelText: 'Quantity received'),
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: _positiveWholeNumberValidator,
  );

  Widget _purchaseCostField(int index) => TextFormField(
    key: ValueKey('purchase-cost-$index'),
    controller: _lines[index].cost,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: const InputDecoration(labelText: 'Unit cost price (GHS)'),
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: _moneyValidator,
  );

  Widget _purchaseSellingField(int index) => TextFormField(
    key: ValueKey('purchase-selling-$index'),
    controller: _lines[index].selling,
    readOnly: !_lines[index].canSetSellingPrice,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: 'Unit selling price (GHS)',
      suffixIcon: _lines[index].canSetSellingPrice
          ? null
          : const Icon(Icons.lock_outline, size: 18),
    ),
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: (value) {
      if (_lines[index].itemId != null &&
          !_lines[index].canSetSellingPrice &&
          _positiveMoneyValidator(value) != null) {
        return 'Set the price in Inventory first';
      }
      return _positiveMoneyValidator(value);
    },
  );

  Widget _purchaseLineTotal(int index) => AnimatedBuilder(
    animation: Listenable.merge([_lines[index].quantity, _lines[index].cost]),
    builder: (context, _) {
      final quantity = int.tryParse(_lines[index].quantity.text.trim()) ?? 0;
      final unitCost = double.tryParse(_lines[index].cost.text.trim()) ?? 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            'LINE TOTAL',
            style: TextStyle(
              color: AppColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            _money(quantity * unitCost),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      );
    },
  );

  Widget _removePurchaseLineButton(int index) => IconButton(
    tooltip: 'Remove item',
    onPressed: _lines.length == 1
        ? null
        : () {
            setState(() {
              final line = _lines.removeAt(index);
              line.dispose();
            });
          },
    icon: const Icon(Icons.remove_circle_outline),
  );

  Widget _compactPurchaseLine(int index) => LayoutBuilder(
    key: ValueKey('purchase-line-$index'),
    builder: (context, constraints) {
      final narrow = constraints.maxWidth < 520;
      final fullWidth = constraints.maxWidth;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _purchaseItemPicker(index)),
              const SizedBox(width: 8),
              SizedBox(width: 48, child: _removePurchaseLineButton(index)),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: narrow ? fullWidth : 180,
                child: _purchaseQuantityField(index),
              ),
              SizedBox(
                width: narrow ? fullWidth : 220,
                child: _purchaseCostField(index),
              ),
              SizedBox(
                width: narrow ? fullWidth : 220,
                child: _purchaseSellingField(index),
              ),
              SizedBox(
                height: 56,
                width: narrow ? fullWidth : 150,
                child: _purchaseLineTotal(index),
              ),
            ],
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add stock'),
    content: SizedBox(
      width: 1040,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _MessageCard(
                icon: Icons.move_to_inbox_outlined,
                title: 'Record stock entering the shop',
                message:
                    'This updates inventory only. It does not create an expense or record another payment. Existing selling prices are fixed here. Change them in Inventory.',
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('stock-received-date'),
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('Date received · ${_ymd(_date)}'),
                ),
              ),
              const SizedBox(height: 14),
              for (var index = 0; index < _lines.length; index++)
                Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [_compactPurchaseLine(index)],
                    ),
                  ),
                ),
              TextButton.icon(
                key: const ValueKey('purchase-add-another-item'),
                onPressed: _addAnotherItem,
                icon: const Icon(Icons.add),
                label: const Text('Add another item'),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 10, bottom: 4),
                child: Text(
                  'Complete the current item before adding another.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
              const SizedBox(height: 8),
              Card(
                margin: EdgeInsets.zero,
                child: ExpansionTile(
                  key: const ValueKey('stock-additional-details'),
                  title: const Text('Additional details'),
                  subtitle: const Text('Reference and notes are optional'),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    TextFormField(
                      key: const ValueKey('stock-source-reference'),
                      controller: _sourceReference,
                      decoration: const InputDecoration(
                        labelText: 'Existing record reference (optional)',
                        hintText: 'Expense, invoice or receipt number',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _notes,
                      maxLines: 2,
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
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Add to inventory'),
      ),
    ],
  );
}

class _ConsignmentDialog extends StatefulWidget {
  const _ConsignmentDialog({
    required this.api,
    required this.contextData,
    required this.items,
    required this.roles,
    this.initialItem,
  });
  final ShopApiClient api;
  final ShopJson contextData;
  final List<ShopJson> items, roles;
  final ShopJson? initialItem;
  @override
  State<_ConsignmentDialog> createState() => _ConsignmentDialogState();
}

class _ConsignmentDialogState extends State<_ConsignmentDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1'),
      _location = TextEditingController(),
      _note = TextEditingController();
  int? _seller, _item;
  bool _saving = false;
  String? _serverError;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialItem;
    final initialId = initial?['id'];
    final isValid =
        initial != null &&
        initial['active'] == true &&
        initialId is int &&
        ((initial['availableQuantity'] as num?)?.toInt() ?? 0) > 0 &&
        widget.items.any(
          (item) => item['id'] == initialId && item['active'] == true,
        );
    if (isValid) _item = initialId;
  }

  ShopJson? get _selectedItem {
    for (final item in widget.items) {
      if (item['id'] == _item) return item;
    }
    return null;
  }

  int? get _availableQuantity =>
      (_selectedItem?['availableQuantity'] as num?)?.toInt();

  String? get _quantityRestriction {
    final available = _availableQuantity;
    final requested = int.tryParse(_quantity.text.trim());
    if (available == null || requested == null || requested <= available) {
      return null;
    }
    return 'Only $available ${_selectedItem?['unitOfMeasure'] ?? 'items'} are available. Reduce the quantity to continue.';
  }

  @override
  void dispose() {
    _quantity.dispose();
    _location.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _quantityRestriction != null) {
      setState(() {});
      return;
    }
    final recipient = _maps(
      widget.contextData['staff'],
    ).firstWhere((person) => person['id'] == _seller);
    final item = _selectedItem!;
    final quantity = int.parse(_quantity.text);
    final available = _availableQuantity ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Prepare this handover?'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Reserve $quantity ${item['unitOfMeasure']} of ${item['displayName']} for ${recipient['name']}?',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              ShopReviewSummary(
                label: 'Available stock after reservation',
                value:
                    '$available → ${available - quantity} ${item['unitOfMeasure']}',
              ),
              const SizedBox(height: 12),
              Text(
                'The stock remains in the central store until ${recipient['name']} physically counts and confirms receipt. Only then will custody move.',
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Back'),
          ),
          FilledButton(
            key: const ValueKey('confirm-stock-issue'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Prepare handover'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
      _serverError = null;
    });
    try {
      await widget.api.createConsignment({
        'sellerId': _seller,
        'itemId': _item,
        'quantity': quantity,
        'locationName': _location.text.trim().isEmpty
            ? null
            : _location.text.trim(),
        'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _serverError = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeSellerIds = widget.roles
        .where(
          (role) =>
              ['SELLER', 'STOCK_HOLDER'].contains(role['roleCode']) &&
              role['active'] != false,
        )
        .map((role) => role['userId'])
        .toSet();
    final staff = _maps(
      widget.contextData['staff'],
    ).where((person) => activeSellerIds.contains(person['id'])).toList();
    return AlertDialog(
      title: const Text('Prepare stock handover'),
      content: SizedBox(
        width: 520,
        child: staff.isEmpty
            ? const _MessageCard(
                icon: Icons.person_add_alt,
                title: 'No active sellers available',
                message: 'Add a seller before preparing a stock handover.',
              )
            : Form(
                key: _form,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonFormField<int>(
                        key: const ValueKey('issue-stock-recipient'),
                        value: _seller,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Person receiving and keeping the stock',
                        ),
                        items: staff
                            .map(
                              (u) => DropdownMenuItem(
                                value: u['id'] as int,
                                child: Text('${u['name']}'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _seller = v),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (v) =>
                            v == null ? 'Select a recipient' : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        key: const ValueKey('issue-stock-item'),
                        value: _item,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Item'),
                        items: widget.items
                            .where(
                              (i) =>
                                  i['active'] == true &&
                                  (i['availableQuantity'] as num).toInt() > 0,
                            )
                            .map(
                              (i) => DropdownMenuItem(
                                value: i['id'] as int,
                                child: Text(
                                  '${i['displayName']} · ${i['availableQuantity']} available',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() {
                          _item = v;
                          _serverError = null;
                          _form.currentState?.validate();
                        }),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (v) => v == null ? 'Select an item' : null,
                      ),
                      if (_selectedItem != null) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${_availableQuantity ?? 0} ${_selectedItem?['unitOfMeasure'] ?? 'items'} available to issue',
                            style: const TextStyle(
                              color: AppColors.green,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const ValueKey('issue-stock-quantity'),
                        controller: _quantity,
                        onChanged: (_) => setState(() {
                          _serverError = null;
                          _form.currentState?.validate();
                        }),
                        keyboardType: TextInputType.number,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        decoration: InputDecoration(
                          labelText: 'Quantity',
                          helperText: _availableQuantity == null
                              ? 'Select an item to see available stock'
                              : 'Maximum available: $_availableQuantity',
                        ),
                        validator: (value) {
                          final basic = _positiveWholeNumberValidator(value);
                          if (basic != null) return basic;
                          return _quantityRestriction;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _location,
                        decoration: const InputDecoration(
                          labelText: 'Collection point (optional)',
                          hintText: 'Main store, Primary block',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _note,
                        decoration: const InputDecoration(
                          labelText: 'Note (optional)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'The recipient must confirm receipt before this stock can be sold.',
                        style: TextStyle(color: AppColors.muted),
                      ),
                      if (_quantityRestriction != null || _serverError != null)
                        Container(
                          key: const ValueKey('issue-stock-restriction'),
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.red.withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppColors.red.withValues(alpha: .35),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: AppColors.red,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  _quantityRestriction ?? _serverError!,
                                  style: const TextStyle(
                                    color: AppColors.red,
                                    fontWeight: FontWeight.w800,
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
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (staff.isNotEmpty)
          FilledButton(
            key: const ValueKey('issue-stock-submit'),
            onPressed: _saving || _quantityRestriction != null ? null : _save,
            child: Text(_saving ? 'Issuing…' : 'Send for confirmation'),
          ),
      ],
    );
  }
}

class _QuarantineTransferDialog extends StatefulWidget {
  const _QuarantineTransferDialog({
    required this.api,
    required this.items,
    this.initialItem,
    this.restore = false,
  });
  final ShopApiClient api;
  final List<ShopJson> items;
  final ShopJson? initialItem;
  final bool restore;

  @override
  State<_QuarantineTransferDialog> createState() =>
      _QuarantineTransferDialogState();
}

class _QuarantineTransferDialogState extends State<_QuarantineTransferDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _price = TextEditingController();
  final _reason = TextEditingController();
  ShopJson? _item;
  bool _confirmed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _item =
        widget.initialItem ??
        (widget.items.length == 1 ? widget.items.first : null);
    if (widget.restore && _item != null) {
      _price.text = (_item!['sellingPrice'] as num? ?? 0).toStringAsFixed(2);
    }
  }

  @override
  void dispose() {
    _quantity.dispose();
    _price.dispose();
    _reason.dispose();
    super.dispose();
  }

  int get _available => _item == null
      ? 0
      : (_item![widget.restore ? 'quarantinedQuantity' : 'availableQuantity']
                    as num? ??
                0)
            .toInt();
  num? get _confirmedPrice => num.tryParse(_price.text.trim());
  bool get _differentPrice =>
      widget.restore &&
      _confirmedPrice != null &&
      _confirmedPrice != _item?['sellingPrice'];

  String? _validateQuantity(String? value) {
    final basic = _positiveWholeNumberValidator(value);
    if (basic != null) return basic;
    return int.parse(value!) > _available
        ? 'Only $_available units are available'
        : null;
  }

  String? _validatePrice(String? value) {
    final amount = num.tryParse(value?.trim() ?? '');
    if (amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        amount > 999999999999.99 ||
        !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value!.trim())) {
      return 'Enter a selling price above zero, with up to 2 decimal places';
    }
    return null;
  }

  bool get _canSubmit =>
      !_saving &&
      _confirmed &&
      _item != null &&
      _validateQuantity(_quantity.text) == null &&
      (!widget.restore || _validatePrice(_price.text) == null) &&
      _reason.text.trim().isNotEmpty;

  Future<void> _save() async {
    if (!_canSubmit || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final result = await widget.api.transferQuarantine(_item!['id'] as int, {
        'action': widget.restore ? 'RESTORE' : 'QUARANTINE',
        'quantity': int.parse(_quantity.text),
        if (widget.restore) 'sellingPrice': _confirmedPrice,
        'reason': _reason.text.trim(),
        'physicallyConfirmed': _confirmed,
        'version': _item!['version'],
      });
      if (!mounted) return;
      final destination =
          result['destination']?['displayName'] ?? _item!['displayName'];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.restore
                ? 'Returned ${_quantity.text} units to inventory as $destination.'
                : 'Moved ${_quantity.text} units to quarantine.',
          ),
        ),
      );
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) _errorSnack(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.restore ? 'Return to inventory' : 'Move stock to quarantine',
    ),
    scrollable: true,
    content: SizedBox(
      width: 500,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.initialItem != null)
              Text(
                '${_item?['displayName']}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              )
            else
              DropdownButtonFormField<int>(
                key: const ValueKey('quarantine-transfer-item'),
                value: _item?['id'] as int?,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Item in central stock',
                ),
                items: widget.items
                    .map(
                      (item) => DropdownMenuItem<int>(
                        value: item['id'] as int,
                        child: Text(
                          "${item['displayName']} · ${item['availableQuantity']} available",
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _saving
                    ? null
                    : (id) => setState(() {
                        _item = widget.items.firstWhere(
                          (item) => item['id'] == id,
                        );
                        _quantity.clear();
                        _confirmed = false;
                      }),
                validator: (value) => value == null ? 'Select an item' : null,
              ),
            if (_item != null) ...[
              const SizedBox(height: 8),
              ShopReviewText(
                prefix:
                    'Available to ${widget.restore ? 'restore' : 'quarantine'}: ',
                value: '$_available ${_item!['unitOfMeasure']}',
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('quarantine-transfer-quantity'),
              controller: _quantity,
              enabled: !_saving,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: widget.restore
                    ? 'Quantity to restore'
                    : 'Quantity to quarantine',
              ),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: _validateQuantity,
              onChanged: (_) => setState(() => _confirmed = false),
            ),
            if (widget.restore) ...[
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('quarantine-transfer-price'),
                controller: _price,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Confirmed selling price per unit (GHS)',
                ),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: _validatePrice,
                onChanged: (_) => setState(() => _confirmed = false),
              ),
              const SizedBox(height: 8),
              Text(
                _differentPrice
                    ? 'These units will enter a separate resale item type at the confirmed price.'
                    : 'Confirm the selling price for these inspected goods.',
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('quarantine-transfer-reason'),
              controller: _reason,
              enabled: !_saving,
              minLines: 2,
              maxLines: 3,
              maxLength: 1000,
              decoration: InputDecoration(
                labelText: widget.restore
                    ? 'Inspection result / reason'
                    : 'Reason for quarantine',
              ),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: _required,
              onChanged: (_) => setState(() {}),
            ),
            CheckboxListTile(
              key: const ValueKey('quarantine-transfer-confirmed'),
              value: _confirmed,
              contentPadding: EdgeInsets.zero,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _confirmed = value == true),
              title: Text(
                widget.restore
                    ? 'I have inspected these goods and confirm they are fit for resale at this price.'
                    : 'I have physically separated these goods for inspection.',
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('quarantine-transfer-submit'),
        onPressed: _canSubmit ? _save : null,
        child: Text(
          _saving
              ? 'Recording…'
              : widget.restore
              ? 'Return to inventory'
              : 'Move to quarantine',
        ),
      ),
    ],
  );
}

class _InventoryAdjustmentDialog extends StatefulWidget {
  const _InventoryAdjustmentDialog({
    required this.api,
    required this.item,
    required this.contextData,
  });
  final ShopApiClient api;
  final ShopJson item;
  final ShopJson contextData;
  @override
  State<_InventoryAdjustmentDialog> createState() =>
      _InventoryAdjustmentDialogState();
}

class _InventoryAdjustmentDialogState
    extends State<_InventoryAdjustmentDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1');
  final _reason = TextEditingController();
  String _type = 'STOCK_REDUCTION';
  int? _approverId;
  bool _saving = false;

  List<ShopJson> get _approvers =>
      _maps(widget.contextData['inventoryApprovers']);
  int get _current =>
      ((widget.item['unassignedQuantity'] ??
                  widget.item['centralQuantity'] ??
                  0)
              as num)
          .toInt();
  int get _reserved => ((widget.item['reservedQuantity'] ?? 0) as num).toInt();
  int? get _entered => int.tryParse(_quantity.text.trim());
  int? get _proposed {
    final value = _entered;
    if (value == null) return null;
    return switch (_type) {
      'STOCK_INCREASE' => _current + value,
      'STOCK_REDUCTION' => _current - value,
      _ => value,
    };
  }

  @override
  void initState() {
    super.initState();
    if (_approvers.length == 1) _approverId = _approvers.first['id'] as int;
  }

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.api.requestInventoryAdjustment({
        'itemId': widget.item['id'],
        'adjustmentType': _type,
        'proposedQuantity': _proposed,
        'reason': _reason.text.trim(),
        'approverId': _approverId,
        'itemVersion': widget.item['version'],
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final proposed = _proposed;
    final unit = '${widget.item['unitOfMeasure']}';
    return AlertDialog(
      title: const Text('Request inventory adjustment'),
      content: SizedBox(
        width: 540,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${widget.item['displayName']}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Current unassigned quantity: $_current $unit${_reserved > 0 ? ' · $_reserved reserved' : ''}',
                  style: const TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: const ValueKey('inventory-adjustment-type'),
                  value: _type,
                  decoration: const InputDecoration(
                    labelText: 'What needs to change?',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'STOCK_REDUCTION',
                      child: Text('Remove damaged, lost or expired stock'),
                    ),
                    DropdownMenuItem(
                      value: 'STOCK_INCREASE',
                      child: Text('Add stock found during a count'),
                    ),
                    DropdownMenuItem(
                      value: 'COUNT_CORRECTION',
                      child: Text('Correct to the physical count'),
                    ),
                  ],
                  onChanged: (value) => setState(() {
                    _type = value!;
                    _form.currentState?.validate();
                  }),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('inventory-adjustment-quantity'),
                  controller: _quantity,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: _type == 'COUNT_CORRECTION'
                        ? 'Actual physical quantity'
                        : _type == 'STOCK_INCREASE'
                        ? 'Quantity to add'
                        : 'Quantity to remove',
                    helperText: _type == 'STOCK_REDUCTION'
                        ? 'Maximum removable now: ${_current - _reserved} $unit'
                        : null,
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) {
                    final parsed = int.tryParse((value ?? '').trim());
                    if (parsed == null || parsed < 0) {
                      return 'Enter a whole quantity of zero or more';
                    }
                    if (_type != 'COUNT_CORRECTION' && parsed == 0) {
                      return 'Enter a quantity greater than zero';
                    }
                    final next = _proposed;
                    if (next == null || next < 0) {
                      return 'The resulting quantity cannot be negative';
                    }
                    if (next < _reserved) {
                      return 'Cannot go below $_reserved reserved items';
                    }
                    if (next == _current) {
                      return 'The proposed quantity must be different';
                    }
                    return null;
                  },
                ),
                if (proposed != null && proposed >= 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.green.withValues(alpha: .07),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: ShopReviewText(
                      prefix: 'Proposed change: ',
                      value: '$_current → $proposed $unit',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('inventory-adjustment-reason'),
                  controller: _reason,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Reason',
                    hintText: 'Explain what happened and how it was verified',
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: _required,
                ),
                const SizedBox(height: 12),
                if (_approvers.isEmpty)
                  const _MessageCard(
                    icon: Icons.info_outline,
                    title: 'Another approver is required',
                    message:
                        'Add another administrator or head teacher before submitting this adjustment.',
                  )
                else
                  ApproverFormField<int>(
                    key: const ValueKey('inventory-adjustment-approver'),
                    value: _approverId,
                    decoration: const InputDecoration(labelText: 'Approver'),
                    options: _approvers
                        .map(
                          (person) => ApproverOption<int>(
                            value: person['id'] as int,
                            name: '${person['name']}',
                            role: '${person['role'] ?? ''}',
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => _approverId = value),
                    validator: (value) =>
                        value == null ? 'Select an approver' : null,
                  ),
                const SizedBox(height: 10),
                const Text(
                  'Inventory will not change until the assigned approver approves this request.',
                  style: TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('inventory-adjustment-submit'),
          onPressed: _saving || _approvers.isEmpty ? null : _save,
          child: Text(_saving ? 'Submitting…' : 'Submit for approval'),
        ),
      ],
    );
  }
}

class _CustomerReturnDialog extends StatefulWidget {
  const _CustomerReturnDialog({
    required this.api,
    required this.sale,
    required this.approvers,
  });
  final ShopApiClient api;
  final ShopJson sale;
  final List<ShopJson> approvers;
  @override
  State<_CustomerReturnDialog> createState() => _CustomerReturnDialogState();
}

class _CustomerReturnDialogState extends State<_CustomerReturnDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1');
  final _reason = TextEditingController();
  late int? _lineId;
  late int? _approverId;
  String _condition = 'GOOD';
  String _outcome = 'REFUND';
  bool _itemsReceived = false;
  bool _loadingReplacement = false;
  int _replacementRequest = 0;
  int? _replacementHolderId;
  List<ShopJson> _replacementStock = [];
  String? _replacementError;
  bool _saving = false;

  List<ShopJson> get _lines {
    final grouped = <(dynamic, dynamic), ShopJson>{};
    for (final line in _maps(widget.sale['lines'])) {
      final returnable = (line['returnableQuantity'] as num? ?? 0).toInt();
      if (returnable <= 0) continue;
      final key = (line['itemId'], line['unitPrice']);
      final group = grouped.putIfAbsent(
        key,
        () => {...line, 'returnableQuantity': 0, 'sourceLines': <ShopJson>[]},
      );
      group['returnableQuantity'] =
          (group['returnableQuantity'] as int) + returnable;
      (group['sourceLines'] as List<ShopJson>).add(line);
    }
    return grouped.values.toList();
  }

  ShopJson? get _line => _lines.cast<ShopJson?>().firstWhere(
    (line) => line?['id'] == _lineId,
    orElse: () => null,
  );

  int get _returnedQuantity => int.tryParse(_quantity.text) ?? 0;
  List<ShopJson> get _replacementHolders => _returnedQuantity > 0
      ? _replacementStock
            .where(
              (holder) =>
                  (holder['availableQuantity'] as num? ?? 0) >=
                  _returnedQuantity,
            )
            .toList()
      : [];
  bool get _replacementAvailable =>
      _replacementHolders.isNotEmpty && !_loadingReplacement;
  num get _refundAmount =>
      (_line?['unitPrice'] as num? ?? 0) * _returnedQuantity;

  Future<void> _loadReplacementStock() async {
    final itemId = _line?['itemId'];
    final request = ++_replacementRequest;
    if (itemId is! int) return;
    setState(() {
      _loadingReplacement = true;
      _replacementStock = [];
      _replacementHolderId = null;
      _replacementError = null;
    });
    try {
      final rows = await widget.api.replacementStock(itemId);
      if (mounted && request == _replacementRequest) {
        setState(() => _replacementStock = rows);
      }
    } catch (_) {
      if (mounted && request == _replacementRequest) {
        setState(
          () => _replacementError =
              'Unable to check replacement stock. Refresh availability to try again.',
        );
      }
    } finally {
      if (mounted && request == _replacementRequest) {
        setState(() {
          _loadingReplacement = false;
          if (!_replacementAvailable && _outcome == 'REPLACEMENT') {
            _outcome = 'REFUND';
          }
        });
      }
    }
  }

  void _quantityChanged() {
    setState(() {
      if (!_replacementAvailable && _outcome == 'REPLACEMENT') {
        _outcome = 'REFUND';
      }
      if (!_replacementHolders.any(
        (row) => row['holderId'] == _replacementHolderId,
      )) {
        _replacementHolderId = null;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _lineId = _lines.isEmpty ? null : _lines.first['id'] as int;
    _approverId = widget.approvers.isEmpty
        ? null
        : widget.approvers.first['id'] as int;
    _loadReplacementStock();
  }

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving ||
        !_form.currentState!.validate() ||
        _lineId == null ||
        !_itemsReceived ||
        (_outcome == 'REPLACEMENT' &&
            (!_replacementAvailable || _replacementHolderId == null))) {
      return;
    }
    setState(() => _saving = true);
    try {
      var remaining = _returnedQuantity;
      final returnLines = <ShopJson>[];
      for (final source in _maps(_line?['sourceLines'])) {
        final count = (source['returnableQuantity'] as num).toInt();
        final take = count < remaining ? count : remaining;
        if (take > 0) {
          returnLines.add({
            'saleLineId': source['id'],
            'quantity': take,
            'condition': _condition,
          });
        }
        remaining -= take;
        if (remaining == 0) break;
      }
      if (remaining != 0) {
        throw StateError('Returned quantity exceeds the sale');
      }
      await widget.api.requestCustomerReturn({
        'saleId': widget.sale['id'],
        'reason': _reason.text.trim(),
        'approverId': _approverId,
        'outcome': _outcome,
        'itemsReceived': _itemsReceived,
        'replacementHolderId': _outcome == 'REPLACEMENT'
            ? _replacementHolderId
            : null,
        'lines': returnLines,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request customer return'),
    scrollable: true,
    content: SizedBox(
      width: 520,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int>(
              key: const ValueKey('customer-return-item'),
              value: _lineId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Item returned'),
              items: _lines
                  .map(
                    (line) => DropdownMenuItem<int>(
                      value: line['id'] as int,
                      child: Text(
                        '${line['itemName']} · ${line['returnableQuantity']} returnable',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                setState(() {
                  _lineId = value;
                  _quantity.text = '1';
                });
                _loadReplacementStock();
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: const ValueKey('customer-return-quantity'),
                    controller: _quantity,
                    onChanged: (_) => _quantityChanged(),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Quantity'),
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) {
                      final basic = _positiveWholeNumberValidator(value);
                      if (basic != null) return basic;
                      final maximum =
                          ((_line?['returnableQuantity'] ?? 0) as num).toInt();
                      return int.parse(value!) > maximum
                          ? 'Maximum returnable is $maximum'
                          : null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('customer-return-condition'),
                    value: _condition,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Condition'),
                    items: const [
                      DropdownMenuItem(
                        value: 'GOOD',
                        child: Text('Good — can be sold'),
                      ),
                      DropdownMenuItem(
                        value: 'DAMAGED',
                        child: Text('Damaged — hold for inspection'),
                      ),
                      DropdownMenuItem(
                        value: 'UNSELLABLE',
                        child: Text('Unsellable — hold for inspection'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _condition = value ?? 'GOOD'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const ValueKey('customer-return-outcome'),
              value: _outcome,
              decoration: const InputDecoration(labelText: 'Requested outcome'),
              items: [
                const DropdownMenuItem(value: 'REFUND', child: Text('Refund')),
                DropdownMenuItem(
                  value: 'REPLACEMENT',
                  enabled: _replacementAvailable,
                  child: Text(
                    _replacementAvailable
                        ? 'Replacement'
                        : 'Replacement — unavailable',
                  ),
                ),
                const DropdownMenuItem(
                  value: 'RETURN_ONLY',
                  child: Text('Return only'),
                ),
              ],
              onChanged: (value) => setState(() {
                _outcome = value ?? 'REFUND';
                _replacementHolderId = null;
              }),
            ),
            if (_loadingReplacement) const LinearProgressIndicator(),
            if (!_loadingReplacement && !_replacementAvailable)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _replacementError ??
                      'Replacement stock is unavailable for this quantity. Choose Refund or Return only.',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
            if (_replacementError != null)
              TextButton(
                onPressed: _loadReplacementStock,
                child: const Text('Refresh availability'),
              ),
            if (_outcome == 'REFUND')
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: _RefundAmountSummary(
                  label: 'Requested refund',
                  amount: _refundAmount,
                ),
              ),
            if (_outcome == 'REPLACEMENT') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                key: const ValueKey('customer-return-replacement-holder'),
                value: _replacementHolderId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Replacement stock holder',
                ),
                items: _replacementHolders
                    .map(
                      (row) => DropdownMenuItem<int>(
                        value: row['holderId'] as int,
                        child: Text(
                          "${row['holderName']} · ${row['availableQuantity']} available",
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) =>
                    setState(() => _replacementHolderId = value),
                validator: (value) =>
                    value == null ? 'Select a replacement stock holder' : null,
              ),
            ],
            CheckboxListTile(
              key: const ValueKey('customer-return-received'),
              value: _itemsReceived,
              onChanged: (value) =>
                  setState(() => _itemsReceived = value == true),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'I have physically received the returned items.',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('customer-return-reason'),
              controller: _reason,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Reason'),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: _required,
            ),
            const SizedBox(height: 12),
            ApproverFormField<int>(
              key: const ValueKey('customer-return-approver'),
              value: _approverId,
              decoration: const InputDecoration(labelText: 'Approver'),
              options: widget.approvers
                  .map(
                    (person) => ApproverOption<int>(
                      value: person['id'] as int,
                      name: '${person['name']}',
                      role: '${person['role'] ?? ''}',
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _approverId = value),
              validator: (value) => value == null
                  ? 'Another administrator must approve this return'
                  : null,
            ),
            const SizedBox(height: 10),
            const Text(
              'Approval records the return and requested outcome. Accounting handles approved refunds; replacements are reserved at approval.',
              style: TextStyle(color: AppColors.muted),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('customer-return-submit'),
        onPressed:
            _saving ||
                !_itemsReceived ||
                (_outcome == 'REPLACEMENT' &&
                    (!_replacementAvailable || _replacementHolderId == null))
            ? null
            : _save,
        child: Text(_saving ? 'Submitting…' : 'Submit for approval'),
      ),
    ],
  );
}

class _CancellationRequestDialog extends StatefulWidget {
  const _CancellationRequestDialog({
    required this.api,
    required this.receipt,
    required this.approvers,
  });
  final ShopApiClient api;
  final ShopJson receipt;
  final List<ShopJson> approvers;
  @override
  State<_CancellationRequestDialog> createState() =>
      _CancellationRequestDialogState();
}

class _CancellationRequestDialogState
    extends State<_CancellationRequestDialog> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  late int? _approverId;
  bool _saving = false;
  @override
  void initState() {
    super.initState();
    _approverId = widget.approvers.isEmpty
        ? null
        : widget.approvers.first['id'] as int;
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.api.requestCollectionCancellation(
        widget.receipt,
        approverId: _approverId!,
        reason: _reason.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request order cancellation'),
    scrollable: true,
    content: SizedBox(
      width: 480,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _receiptBuyer(widget.receipt),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Text(
              displayPublicIds('${widget.receipt['reference']}'),
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            ShopReviewSummary(
              label: 'Payment to refund if approved',
              value: _money(widget.receipt['sale']?['totalAmount']),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _reason,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Reason'),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: _required,
            ),
            const SizedBox(height: 12),
            ApproverFormField<int>(
              value: _approverId,
              decoration: const InputDecoration(labelText: 'Approver'),
              options: widget.approvers
                  .map(
                    (person) => ApproverOption<int>(
                      value: person['id'] as int,
                      name: '${person['name']}',
                      role: '${person['role'] ?? ''}',
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _approverId = value),
              validator: (value) => value == null ? 'Select an approver' : null,
            ),
            if (widget.approvers.isEmpty)
              const Text(
                'An independent administrator or head teacher must be available before this request can be submitted.',
              ),
            const SizedBox(height: 10),
            const Text(
              'The goods stay reserved until another person approves. The refund is then issued separately.',
              style: TextStyle(color: AppColors.muted),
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
        onPressed: _saving || widget.approvers.isEmpty ? null : _save,
        child: Text(_saving ? 'Submitting…' : 'Submit for approval'),
      ),
    ],
  );
}

class _ReplacementReleaseDialog extends StatefulWidget {
  const _ReplacementReleaseDialog({required this.api, required this.row});
  final ShopApiClient api;
  final ShopJson row;
  @override
  State<_ReplacementReleaseDialog> createState() =>
      _ReplacementReleaseDialogState();
}

class _ReplacementReleaseDialogState extends State<_ReplacementReleaseDialog> {
  final _token = TextEditingController();
  bool _handedOver = false;
  bool _saving = false;
  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _release() async {
    if (_saving || !_handedOver || _token.text.trim().isEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.api.releaseReplacement(widget.row, _token.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Release replacement goods'),
    scrollable: true,
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CollectionReviewDetails(
            buyer: '${widget.row['buyerName']}',
            reference: '${widget.row['receiptReference']}',
            lines: widget.row['lines'],
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('replacement-token'),
            controller: _token,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Customer replacement token',
            ),
          ),
          CheckboxListTile(
            key: const ValueKey('replacement-handed-over'),
            value: _handedOver,
            onChanged: (value) => setState(() => _handedOver = value == true),
            title: const Text(
              'I have handed the replacement goods to the customer.',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Back'),
      ),
      FilledButton(
        key: const ValueKey('confirm-replacement-release'),
        onPressed: _saving || !_handedOver || _token.text.trim().isEmpty
            ? null
            : _release,
        child: Text(_saving ? 'Recording…' : 'Confirm release'),
      ),
    ],
  );
}

class _ReceiveStaffReturnDialog extends StatefulWidget {
  const _ReceiveStaffReturnDialog({
    required this.api,
    required this.staffReturn,
  });
  final ShopApiClient api;
  final ShopJson staffReturn;
  @override
  State<_ReceiveStaffReturnDialog> createState() =>
      _ReceiveStaffReturnDialogState();
}

class _ReceiveStaffReturnDialogState extends State<_ReceiveStaffReturnDialog> {
  final _note = TextEditingController();
  String _condition = 'GOOD';
  bool _saving = false;
  int? _confirmedQuantity;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final receivedQuantity = _confirmedQuantity;
    if (receivedQuantity == null || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.api.receiveStaffReturn(
        widget.staffReturn,
        action: 'RECEIVE',
        receivedQuantity: receivedQuantity,
        itemsInRecipientPossession: true,
        condition: _condition,
        note: _note.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Receive returned stock'),
    scrollable: true,
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${widget.staffReturn['holderName']} · ${widget.staffReturn['itemName']}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          StockReceiptFields(
            quantityKey: const ValueKey('staff-return-received-quantity'),
            expectedQuantity: (widget.staffReturn['requestedQuantity'] as num)
                .toInt(),
            onConfirmedQuantityChanged: (quantity) =>
                setState(() => _confirmedQuantity = quantity),
            enabled: !_saving,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const ValueKey('staff-return-condition'),
            value: _condition,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Condition'),
            items: const [
              DropdownMenuItem(value: 'GOOD', child: Text('Good')),
              DropdownMenuItem(
                value: 'DAMAGED',
                child: Text('Damaged — hold for inspection'),
              ),
              DropdownMenuItem(
                value: 'UNSELLABLE',
                child: Text('Unsellable — hold for inspection'),
              ),
            ],
            onChanged: (value) => setState(() => _condition = value ?? 'GOOD'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _note,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Receiving note (optional)',
            ),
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
        key: const ValueKey('staff-return-receive-submit'),
        onPressed: _saving || _confirmedQuantity == null ? null : _save,
        child: Text(_saving ? 'Receiving…' : 'Confirm receipt'),
      ),
    ],
  );
}

class _ReturnDialog extends StatefulWidget {
  const _ReturnDialog({required this.api, required this.consignment});
  final ShopApiClient api;
  final ShopJson consignment;
  @override
  State<_ReturnDialog> createState() => _ReturnDialogState();
}

class _ReturnDialogState extends State<_ReturnDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1'),
      _reason = TextEditingController();
  bool _saving = false;
  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.api.returnStock(
        widget.consignment,
        int.parse(_quantity.text),
        _reason.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Hand back unsold stock'),
    scrollable: true,
    content: SizedBox(
      width: 460,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.consignment['itemName']}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            ShopReviewText(
              value:
                  '${widget.consignment['availableQuantity'] ?? widget.consignment['remainingQuantity']}',
              suffix: ' available to return',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _quantity,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantity handing back',
              ),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (v) {
                final basic = _positiveWholeNumberValidator(v);
                if (basic != null) return basic;
                return int.parse(v!) >
                        ((widget.consignment['availableQuantity'] ??
                                    widget.consignment['remainingQuantity'])
                                as num)
                            .toInt()
                    ? 'Cannot exceed remaining stock'
                    : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _reason,
              decoration: const InputDecoration(labelText: 'Reason'),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: _required,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Submitting…' : 'Submit hand-back'),
      ),
    ],
  );
}

class _SaleLineDraft {
  _SaleLineDraft(this.choice);

  final ShopJson choice;
  String quantity = '1';
  int get count => int.tryParse(quantity) ?? 0;
}

class _SaleDialog extends StatefulWidget {
  const _SaleDialog({
    required this.api,
    required this.choices,
    required this.contextData,
    required this.collectFromStore,
  });
  final ShopApiClient api;
  final List<ShopJson> choices;
  final ShopJson contextData;
  final bool collectFromStore;
  @override
  State<_SaleDialog> createState() => _SaleDialogState();
}

class _SaleDialogState extends State<_SaleDialog> {
  final _form = GlobalKey<FormState>();
  final _studentSearch = TextEditingController(),
      _buyerName = TextEditingController(),
      _buyerReference = TextEditingController(),
      _momo = TextEditingController();
  final _itemSearch = TextEditingController();
  final _itemFocus = FocusNode();
  final List<_SaleLineDraft> _lines = [];
  bool _addingItem = false;
  late final _itemChoices = _groupAvailableStock();
  List<ShopJson> _students = [];
  ShopJson? _student, _result;
  int? _staffBuyer;
  Timer? _studentSearchDebounce;
  int _studentSearchGeneration = 0;
  String _buyerType = 'STUDENT';
  String _payment = 'CASH';
  bool _saving = false, _searching = false;

  @override
  void dispose() {
    _studentSearchDebounce?.cancel();
    _studentSearch.dispose();
    _buyerName.dispose();
    _buyerReference.dispose();
    _momo.dispose();
    _itemSearch.dispose();
    _itemFocus.dispose();
    super.dispose();
  }

  int _id(ShopJson c) => c['id'] as int;
  String _name(ShopJson c) => '${c['itemName']}';
  int _available(ShopJson c) =>
      ((c['availableQuantity'] ?? c['remainingQuantity']) as num? ?? 0).toInt();
  double _price(ShopJson c) => (c['sellingPrice'] as num).toDouble();
  List<ShopJson> get _staff => _maps(widget.contextData['staff']);

  int? _stockHolderId(ShopJson choice) =>
      ((choice['holderId'] ?? choice['sellerId']) as num?)?.toInt();

  String _stockHolderName(ShopJson choice) =>
      '${choice['holderName'] ?? choice['sellerName'] ?? 'Stock holder'}';

  List<ShopJson> _groupAvailableStock() {
    final grouped = <(int?, dynamic), ShopJson>{};
    for (final choice in widget.choices) {
      if (_available(choice) <= 0 ||
          (choice['status'] != null &&
              !const {'ACTIVE', 'SOLD_OUT'}.contains(choice['status'])) ||
          (widget.collectFromStore && _stockHolderId(choice) == null)) {
        continue;
      }
      final key = (_stockHolderId(choice), choice['itemId']);
      final item = grouped.putIfAbsent(
        key,
        () => {...choice, 'availableQuantity': 0},
      );
      item['availableQuantity'] = _available(item) + _available(choice);
    }
    return grouped.values.toList();
  }

  String _staffName(ShopJson person) =>
      '${person['name'] ?? person['fullName'] ?? person['username'] ?? ''}';

  ShopJson? _staffById(int? id) {
    if (id == null) return null;
    for (final person in _staff) {
      if (person['id'] == id) return person;
    }
    return null;
  }

  List<ShopJson> get _staffMatches {
    final query = _buyerName.text.trim().toLowerCase();
    if (query.isEmpty || _staffBuyer != null) return const [];
    return _staff
        .where((person) {
          final searchable = [
            _staffName(person),
            person['username'],
            person['email'],
            person['staffId'],
          ].whereType<Object>().join(' ').toLowerCase();
          return searchable.contains(query);
        })
        .take(8)
        .toList();
  }

  String get _buyerTypeLabel => switch (_buyerType) {
    'GUARDIAN' => 'Guardian or parent',
    'WALK_IN' => 'Walk-in buyer',
    'OTHER' => 'Other buyer',
    _ => 'Buyer',
  };
  List<ShopJson> get _itemMatches {
    final query = _itemSearch.text.trim().toLowerCase();
    if (query.isEmpty) return const [];
    final terms = query.split(RegExp(r'\s+'));
    final matches = _itemChoices.where((choice) {
      final searchable = [
        _name(choice),
        choice['sku'],
        choice['itemCode'],
      ].whereType<Object>().join(' ').toLowerCase();
      return terms.every(searchable.contains);
    }).toList();
    matches.sort((left, right) {
      final leftName = _name(left).toLowerCase();
      final rightName = _name(right).toLowerCase();
      final leftPrefix = leftName.startsWith(query);
      final rightPrefix = rightName.startsWith(query);
      if (leftPrefix != rightPrefix) return leftPrefix ? -1 : 1;
      final byName = leftName.compareTo(rightName);
      return byName != 0
          ? byName
          : _stockHolderName(left).compareTo(_stockHolderName(right));
    });
    return matches;
  }

  void _addItem(ShopJson choice) {
    if (_lines.any((line) => line.choice == choice)) {
      _errorSnack(
        context,
        'This item is already in the basket. Change its quantity there.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _lines.add(_SaleLineDraft(choice));
      _itemSearch.clear();
      _addingItem = false;
    });
  }

  void _startAddingItem() {
    setState(() => _addingItem = true);
    _itemFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _itemFocus.context;
      if (mounted && field != null) {
        Scrollable.ensureVisible(field, alignment: 0.2);
      }
    });
  }

  Widget _itemPicker() {
    final matches = _itemMatches;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in _lines) _basketRow(line),
        if (_lines.isNotEmpty && !_addingItem)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _startAddingItem,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add another item'),
            ),
          )
        else ...[
          if (_lines.isNotEmpty) const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('shop-sale-item-search-0'),
            focusNode: _itemFocus,
            controller: _itemSearch,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search item name or code',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _lines.isNotEmpty
                  ? IconButton(
                      tooltip: 'Cancel adding item',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                        _itemSearch.clear();
                        _addingItem = false;
                      }),
                    )
                  : _itemSearch.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(_itemSearch.clear),
                    ),
            ),
            validator: (_) =>
                _lines.isEmpty ? 'Select at least one item.' : null,
          ),
          if (matches.isNotEmpty)
            _ItemSuggestions(
              key: const ValueKey('shop-sale-item-suggestions-0'),
              query: _itemSearch.text.trim(),
              rows: matches,
              nameOf: _name,
              availableOf: _available,
              detailOf: _stockHolderName,
              onSelected: _addItem,
            )
          else if (_itemSearch.text.trim().isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No available items match your search.',
                style: TextStyle(color: AppColors.muted),
              ),
            ),
        ],
      ],
    );
  }

  String? _quantityError(_SaleLineDraft line) {
    if (line.count <= 0) return 'Enter a whole quantity above zero.';
    final available = _available(line.choice);
    return line.count > available
        ? 'Only $available available from this seller.'
        : null;
  }

  Widget _basketRow(_SaleLineDraft line) {
    final item = line.choice;
    final error = _quantityError(line);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_name(item), style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(
          '${_stockHolderName(item)} · ${_money(_price(item))} each',
          style: const TextStyle(color: AppColors.muted, fontSize: 13),
        ),
      ],
    );
    final quantity = Semantics(
      label: 'Quantity of ${_name(item)} from ${_stockHolderName(item)}',
      child: SizedBox(
        width: 68,
        child: TextFormField(
          key: ValueKey('shop-sale-quantity-${_id(item)}'),
          initialValue: line.quantity,
          onChanged: (value) => setState(() => line.quantity = value),
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Qty',
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          ),
        ),
      ),
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        quantity,
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            _money(_price(item) * line.count),
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          tooltip: 'Remove ${_name(item)} from ${_stockHolderName(item)}',
          onPressed: () => setState(() => _lines.remove(line)),
          icon: const Icon(Icons.close, size: 18),
        ),
      ],
    );
    return Padding(
      key: ObjectKey(line),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 420) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    details,
                    const SizedBox(height: 4),
                    Align(alignment: Alignment.centerRight, child: controls),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: details),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: controls,
                    ),
                  ),
                ],
              );
            },
          ),
          if (error != null)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (line != _lines.last) const Divider(height: 12),
        ],
      ),
    );
  }

  double get _total =>
      _lines.fold(0, (sum, line) => sum + _price(line.choice) * line.count);

  void _studentSearchChanged(String value) {
    if (_student != null && value.trim() != '${_student!['name']}'.trim()) {
      _student = null;
    }
    _studentSearchDebounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      setState(() {
        _students = [];
        _searching = false;
      });
      return;
    }
    setState(() {});
    _studentSearchDebounce = Timer(
      const Duration(milliseconds: 300),
      _searchStudent,
    );
  }

  Future<void> _searchStudent() async {
    final q = _studentSearch.text.trim();
    if (q.length < 2) return;
    final generation = ++_studentSearchGeneration;
    setState(() => _searching = true);
    try {
      final rows = await widget.api.students(q);
      if (mounted && generation == _studentSearchGeneration) {
        setState(() => _students = rows.take(8).toList());
      }
    } catch (e) {
      if (mounted && generation == _studentSearchGeneration) {
        setState(() => _students = []);
      }
    } finally {
      if (mounted && generation == _studentSearchGeneration) {
        setState(() => _searching = false);
      }
    }
  }

  Future<void> _save() async {
    if (_saving ||
        !_form.currentState!.validate() ||
        _lines.any((line) => _quantityError(line) != null)) {
      return;
    }
    setState(() => _saving = true);
    try {
      final body = <String, dynamic>{
        'buyerType': _buyerType,
        'studentCustomId': _buyerType == 'STUDENT'
            ? (_student == null ? null : _student!['customStudentId'])
            : null,
        'buyerUserId': _buyerType == 'STAFF' ? _staffBuyer : null,
        'buyerName': switch (_buyerType) {
          'STUDENT' when _student == null => _studentSearch.text.trim(),
          'STAFF' when _staffBuyer == null => _buyerName.text.trim(),
          'GUARDIAN' || 'WALK_IN' || 'OTHER' => _buyerName.text.trim(),
          _ => null,
        },
        'buyerReference': _buyerReference.text.trim().isEmpty
            ? null
            : _buyerReference.text.trim(),
        'paymentMethod': _payment,
        'momoReference': _payment == 'MOMO' ? _momo.text.trim() : null,
        'fulfillmentMode': widget.collectFromStore
            ? 'STORE_COLLECTION'
            : 'IMMEDIATE_RELEASE',
        'lines': _lines.map((l) {
          final c = l.choice;
          return {
            'itemId': c['itemId'],
            'consignmentId': c['id'],
            'stockHolderId': _stockHolderId(c),
            'quantity': l.count,
            'expectedUnitPrice': _price(c),
          };
        }).toList(),
      };
      final result = widget.collectFromStore
          ? await widget.api.issueReceipt(body)
          : await widget.api.sellerSale(body);
      if (mounted) setState(() => _result = result);
    } catch (e) {
      if (mounted) _errorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  ShopJson _receiptData() {
    final serverSale = _result?['sale'];
    final sale = serverSale is Map
        ? Map<String, dynamic>.from(serverSale)
        : <String, dynamic>{};
    final buyerName = _buyerType == 'STUDENT'
        ? (_student?['name'] ?? _studentSearch.text.trim())
        : _buyerName.text.trim();
    final saleLines = sale['lines'] is List
        ? sale['lines']
        : _lines.map((line) {
            final choice = line.choice;
            final quantity = line.count;
            final unitPrice = _price(choice);
            return {
              'itemName': _name(choice),
              'itemId': choice['itemId'],
              'holderId': _stockHolderId(choice),
              'holderName': _stockHolderName(choice),
              'locationName': choice['locationName'],
              'quantity': quantity,
              'unitPrice': unitPrice,
              'lineTotal': unitPrice * quantity,
            };
          }).toList();
    final split =
        widget.collectFromStore &&
        _lines.map((line) => _stockHolderId(line.choice)).toSet().length > 1;
    return {
      ...?_result,
      'splitCollection': split,
      'issuedAt': _result?['issuedAt'] ?? DateTime.now().toIso8601String(),
      'cashierName':
          _result?['cashierName'] ?? widget.contextData['currentUserName'],
      if (!split)
        'custodianName':
            _result?['custodianName'] ?? _stockHolderName(_lines.first.choice),
      'sale': {
        ...sale,
        'modelType':
            sale['modelType'] ??
            (widget.collectFromStore
                ? 'STORE_COLLECTION'
                : 'IMMEDIATE_RELEASE'),
        'buyerType': sale['buyerType'] ?? _buyerType,
        'buyerName': sale['buyerName'] ?? buyerName,
        'paymentMethod': sale['paymentMethod'] ?? _payment,
        'momoReference':
            sale['momoReference'] ??
            (_payment == 'MOMO' ? _momo.text.trim() : null),
        'totalAmount': sale['totalAmount'] ?? _total,
        'lines': saleLines,
      },
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_result != null) {
      return _ShopReceiptDialog(
        receipt: _receiptData(),
        schoolName: '${widget.contextData['schoolName'] ?? 'School shop'}',
        onDone: () => Navigator.pop(context, true),
      );
    }
    final compact = MediaQuery.sizeOf(context).width < 520;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(
        widget.collectFromStore
            ? 'Sell for later collection'
            : 'Sell and hand over now',
      ),
      content: SizedBox(
        width: 760,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _itemPicker(),
                const Divider(height: 28),
                DropdownButtonFormField<String>(
                  key: const ValueKey('shop-buyer-type'),
                  value: _buyerType,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Buyer type'),
                  items: const [
                    DropdownMenuItem(value: 'STUDENT', child: Text('Student')),
                    DropdownMenuItem(
                      value: 'STAFF',
                      child: Text('Staff member'),
                    ),
                    DropdownMenuItem(
                      value: 'GUARDIAN',
                      child: Text('Guardian or parent'),
                    ),
                    DropdownMenuItem(
                      value: 'WALK_IN',
                      child: Text('Walk-in buyer'),
                    ),
                    DropdownMenuItem(value: 'OTHER', child: Text('Other')),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() {
                      _buyerType = value;
                      _student = null;
                      _students = [];
                      _staffBuyer = null;
                      _studentSearch.clear();
                      _buyerName.clear();
                      _buyerReference.clear();
                    });
                  },
                ),
                const SizedBox(height: 12),
                if (_buyerType == 'STUDENT')
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        key: const ValueKey('shop-student-buyer-search'),
                        controller: _studentSearch,
                        onChanged: _studentSearchChanged,
                        onFieldSubmitted: (_) => _searchStudent(),
                        decoration: InputDecoration(
                          labelText: 'Student name or ID',
                          hintText: 'Start typing to find a student',
                          helperText: _student == null
                              ? 'Select a suggestion, or keep the typed name if the buyer is not listed.'
                              : 'Selected · ${_student!['customStudentId']}',
                          suffixIcon: _searching
                              ? const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : _student != null
                              ? const Icon(
                                  Icons.check_circle,
                                  color: AppColors.green,
                                )
                              : const Icon(Icons.search),
                        ),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter the student name'
                            : null,
                      ),
                      if (_student == null && _students.isNotEmpty)
                        _BuyerSuggestions(
                          key: const ValueKey('shop-student-suggestions'),
                          rows: _students,
                          nameOf: (person) => '${person['name']}',
                          detailOf: (person) =>
                              '${person['customStudentId']} · ${person['className'] ?? ''} ${person['section'] ?? ''}'
                                  .trim(),
                          onSelected: (person) => setState(() {
                            _studentSearchDebounce?.cancel();
                            _student = person;
                            _studentSearch.text = '${person['name']}';
                            _students = [];
                          }),
                        ),
                    ],
                  )
                else if (_buyerType == 'STAFF')
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        key: const ValueKey('shop-staff-buyer-search'),
                        controller: _buyerName,
                        onChanged: (value) => setState(() {
                          if (_staffBuyer == null) return;
                          final selected = _staffById(_staffBuyer);
                          if (selected == null ||
                              value.trim() != _staffName(selected).trim()) {
                            _staffBuyer = null;
                          }
                        }),
                        decoration: InputDecoration(
                          labelText: 'Staff name',
                          hintText: 'Start typing to find a staff member',
                          helperText: _staffBuyer == null
                              ? 'Select a suggestion, or keep the typed name if the buyer is not listed.'
                              : 'Staff member selected',
                          suffixIcon: _staffBuyer == null
                              ? const Icon(Icons.search)
                              : const Icon(
                                  Icons.check_circle,
                                  color: AppColors.green,
                                ),
                        ),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter the staff member name'
                            : null,
                      ),
                      if (_staffMatches.isNotEmpty)
                        _BuyerSuggestions(
                          key: const ValueKey('shop-staff-suggestions'),
                          rows: _staffMatches,
                          nameOf: _staffName,
                          detailOf: (person) =>
                              '${person['staffId'] ?? person['email'] ?? person['username'] ?? 'School staff'}',
                          onSelected: (person) => setState(() {
                            _staffBuyer = person['id'] as int;
                            _buyerName.text = _staffName(person);
                          }),
                        ),
                    ],
                  )
                else
                  TextFormField(
                    key: const ValueKey('shop-other-buyer-name'),
                    controller: _buyerName,
                    decoration: InputDecoration(
                      labelText: '$_buyerTypeLabel name',
                    ),
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter the ${_buyerTypeLabel.toLowerCase()} name'
                        : null,
                  ),
                if (_buyerType != 'STUDENT') ...[
                  const SizedBox(height: 10),
                  TextFormField(
                    key: const ValueKey('shop-buyer-reference'),
                    controller: _buyerReference,
                    decoration: const InputDecoration(
                      labelText: 'Phone, ID or reference (optional)',
                    ),
                  ),
                ],
                const Divider(height: 28),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'CASH',
                      icon: Icon(Icons.payments_outlined),
                      label: Text('Cash'),
                    ),
                    ButtonSegment(
                      value: 'MOMO',
                      icon: Icon(Icons.phone_android_outlined),
                      label: Text('MoMo'),
                    ),
                  ],
                  selected: {_payment},
                  onSelectionChanged: (v) => setState(() => _payment = v.first),
                ),
                if (_payment == 'MOMO') ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _momo,
                    decoration: const InputDecoration(
                      labelText: 'MoMo transaction reference',
                    ),
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: _required,
                  ),
                ],
                if (!compact) ...[
                  const SizedBox(height: 16),
                  ShopReviewSummary(label: 'Sale total', value: _money(_total)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (compact)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Sale total'),
              Text(
                _money(_total),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                ),
              ),
            ],
          ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              _saving ||
                  _lines.isEmpty ||
                  _lines.any((line) => _quantityError(line) != null)
              ? null
              : _save,
          child: Text(
            _saving
                ? 'Saving…'
                : widget.collectFromStore
                ? 'Receive payment and create token'
                : 'Record payment and release',
          ),
        ),
      ],
    );
  }
}

class _ShopReceiptDialog extends StatefulWidget {
  const _ShopReceiptDialog({
    required this.receipt,
    required this.schoolName,
    required this.onDone,
    this.title = 'Payment received',
    this.additionalActions = const [],
  });

  final ShopJson receipt;
  final String schoolName;
  final VoidCallback onDone;
  final String title;
  final List<Widget> additionalActions;

  @override
  State<_ShopReceiptDialog> createState() => _ShopReceiptDialogState();
}

class _ShopReceiptDialogState extends State<_ShopReceiptDialog> {
  String? _working;

  ShopJson get _sale => widget.receipt['sale'] is Map
      ? Map<String, dynamic>.from(widget.receipt['sale'] as Map)
      : <String, dynamic>{};
  String get _reference => '${widget.receipt['reference'] ?? 'SHOP-RECEIPT'}';
  String get _fileName =>
      '${_reference.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '-')}.pdf';

  Future<void> _runReceiptAction(String action) async {
    setState(() => _working = action);
    try {
      final bytes = await buildShopReceiptPdf(
        receipt: widget.receipt,
        schoolName: widget.schoolName,
      );
      final success = switch (action) {
        'download' => await downloadReportPdf(_fileName, bytes),
        'print' => await Printing.layoutPdf(
          name: _fileName,
          onLayout: (_) async => bytes,
        ),
        'share' => await Printing.sharePdf(
          bytes: bytes,
          filename: _fileName,
          subject: '${widget.schoolName} shop receipt',
          body: 'Receipt $_reference',
        ),
        _ => false,
      };
      if (!success && mounted) {
        _errorSnack(
          context,
          action == 'share'
              ? 'Sharing is not available on this device. Download the receipt instead.'
              : 'The receipt could not be ${action == 'print' ? 'opened for printing' : 'downloaded'}.',
        );
      }
    } catch (error) {
      if (mounted) _errorSnack(context, error);
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final token = '${widget.receipt['pickupToken'] ?? ''}'.trim();
    final issuedAt = widget.receipt['issuedAt'];
    final paymentMethod = '${_sale['paymentMethod'] ?? 'CASH'}'.toUpperCase();
    final paymentReference = '${_sale['momoReference'] ?? ''}'.trim();
    final paymentLabel = paymentMethod == 'MOMO'
        ? 'Mobile Money${paymentReference.isEmpty ? '' : ' · $paymentReference'}'
        : _status(paymentMethod);
    final compact = MediaQuery.sizeOf(context).width < 580;
    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 40,
        vertical: 24,
      ),
      contentPadding: compact
          ? const EdgeInsets.all(12)
          : const EdgeInsets.fromLTRB(24, 20, 24, 24),
      titlePadding: compact
          ? const EdgeInsets.fromLTRB(16, 10, 8, 0)
          : const EdgeInsets.fromLTRB(24, 20, 12, 12),
      title: Row(
        children: [
          const Icon(Icons.check_circle, color: AppColors.green),
          const SizedBox(width: 10),
          Expanded(child: Text(widget.title)),
          IconButton(onPressed: widget.onDone, icon: const Icon(Icons.close)),
        ],
      ),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Container(
            key: const ValueKey('shop-receipt-preview'),
            padding: EdgeInsets.all(compact ? 12 : 22),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.schoolName,
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const Text(
                          'SCHOOL SHOP RECEIPT',
                          style: TextStyle(
                            color: AppColors.green,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                      ],
                    ),
                    _ReceiptStatusPill(shopReceiptStatusLabel(widget.receipt)),
                  ],
                ),
                Divider(height: compact ? 18 : 30),
                if (compact)
                  SelectableText(
                    _reference,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  )
                else
                  _ReceiptDetail(label: 'Receipt number', value: _reference),
                _ReceiptDetail(
                  label: 'Date',
                  value:
                      '${_dateLabel(issuedAt)}${_timeLabel(issuedAt).isEmpty ? '' : ' · ${_timeLabel(issuedAt)}'}',
                ),
                _ReceiptDetail(
                  label: 'Buyer',
                  value:
                      '${_sale['buyerName'] ?? _sale['studentName'] ?? 'Not specified'}',
                ),
                _ReceiptDetail(label: 'Payment', value: paymentLabel),
                _ReceiptDetail(
                  label: 'Received by',
                  value:
                      '${widget.receipt['cashierName'] ?? _sale['processedByName'] ?? 'School shop'}',
                ),
                SizedBox(height: compact ? 8 : 18),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  color: AppColors.green.withValues(alpha: .07),
                  child: const Row(
                    children: [
                      Expanded(
                        child: Text(
                          'ITEM',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 45,
                        child: Text(
                          'QTY',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 100,
                        child: Text(
                          'TOTAL',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final section in shopReceiptSections(widget.receipt)) ...[
                  if (section.heading != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 14, 10, 4),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text(
                            section.heading!,
                            style: const TextStyle(
                              color: AppColors.navy,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (section.status != null)
                            Text(
                              section.status!,
                              style: const TextStyle(
                                color: AppColors.green,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  for (final line in section.lines)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: AppColors.border),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${line['itemName'] ?? 'Item'}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (shopReceiptLineRefund(line).isNotEmpty)
                                  Text(
                                    shopReceiptLineRefund(line),
                                    style: const TextStyle(
                                      color: AppColors.green,
                                      fontSize: 13,
                                    ),
                                  ),
                                Text(
                                  '${_money(line['unitPrice'])} each',
                                  style: const TextStyle(
                                    color: AppColors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 45,
                            child: Text(
                              '${line['quantity'] ?? 0}',
                              textAlign: TextAlign.right,
                            ),
                          ),
                          SizedBox(
                            width: 100,
                            child: Text(
                              _money(line['lineTotal']),
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      const Text(
                        'TOTAL PAID',
                        style: TextStyle(
                          color: AppColors.muted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Flexible(
                        child: Text(
                          _money(_sale['totalAmount']),
                          key: const ValueKey('shop-receipt-total'),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if ((_sale['refundedAmount'] as num? ?? 0) > 0) ...[
                  _ReceiptDetail(
                    label: 'Refunded',
                    value: _money(_sale['refundedAmount']),
                  ),
                  _ReceiptDetail(
                    label: 'Net payment',
                    value: _money(
                      _sale['netAmount'] ??
                          ((_sale['totalAmount'] as num? ?? 0) -
                              (_sale['refundedAmount'] as num? ?? 0)),
                    ),
                  ),
                ],
                if (token.isNotEmpty &&
                    shopReceiptAwaitingCollection(widget.receipt)) ...[
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.green.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.green.withValues(alpha: .35),
                      ),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'COLLECTION TOKEN',
                          style: TextStyle(
                            color: AppColors.green,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                          ),
                        ),
                        SelectableText(
                          token,
                          key: const ValueKey('shop-receipt-token'),
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 4,
                          ),
                        ),
                        Text(
                          widget.receipt['splitCollection'] == true
                              ? 'Show this token to each seller to collect your items.'
                              : 'Present this receipt and token to ${widget.receipt['custodianName'] ?? 'the store'} to collect the items.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actionsOverflowAlignment: OverflowBarAlignment.end,
      actions: [
        ...widget.additionalActions,
        if (compact)
          PopupMenuButton<String>(
            tooltip: 'Receipt options',
            enabled: _working == null,
            onSelected: _runReceiptAction,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'download', child: Text('Download PDF')),
              PopupMenuItem(value: 'print', child: Text('Print')),
              PopupMenuItem(value: 'share', child: Text('Share')),
            ],
            icon: const ExcludeSemantics(
              child: Text(
                'Receipt options',
                style: TextStyle(color: AppColors.green),
              ),
            ),
          )
        else ...[
          OutlinedButton.icon(
            key: const ValueKey('shop-share-receipt'),
            onPressed: _working == null
                ? () => _runReceiptAction('share')
                : null,
            icon: const Icon(Icons.ios_share_outlined),
            label: const Text('Share'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('shop-download-receipt'),
            onPressed: _working == null
                ? () => _runReceiptAction('download')
                : null,
            icon: const Icon(Icons.download_outlined),
            label: const Text('Download PDF'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('shop-print-receipt'),
            onPressed: _working == null
                ? () => _runReceiptAction('print')
                : null,
            icon: const Icon(Icons.print_outlined),
            label: const Text('Print'),
          ),
        ],
        FilledButton(
          onPressed: _working == null ? widget.onDone : null,
          child: Text(_working == null ? 'Done' : 'Preparing…'),
        ),
      ],
    );
  }
}

class _ReceiptDetail extends StatelessWidget {
  const _ReceiptDetail({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          flex: 2,
          child: Text(label, style: const TextStyle(color: AppColors.muted)),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: SelectableText(
            displayPublicIds(value),
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _ReceiptStatusPill extends StatelessWidget {
  const _ReceiptStatusPill(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: AppColors.green.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: AppColors.green,
        fontSize: 12,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _BuyerSuggestions extends StatelessWidget {
  const _BuyerSuggestions({
    super.key,
    required this.rows,
    required this.nameOf,
    required this.detailOf,
    required this.onSelected,
  });

  final List<ShopJson> rows;
  final String Function(ShopJson) nameOf;
  final String Function(ShopJson) detailOf;
  final ValueChanged<ShopJson> onSelected;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 6),
    constraints: const BoxConstraints(maxHeight: 220),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(10),
      boxShadow: const [
        BoxShadow(
          color: Color(0x12000000),
          blurRadius: 10,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: ListView.separated(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final person = rows[index];
        return ListTile(
          dense: true,
          leading: const CircleAvatar(
            radius: 16,
            child: Icon(Icons.person_outline, size: 18),
          ),
          title: Text(nameOf(person)),
          subtitle: Text(detailOf(person)),
          onTap: () => onSelected(person),
        );
      },
    ),
  );
}

class _ItemSuggestions extends StatelessWidget {
  const _ItemSuggestions({
    super.key,
    required this.query,
    required this.rows,
    required this.nameOf,
    required this.availableOf,
    required this.detailOf,
    required this.onSelected,
  });

  final String query;
  final List<ShopJson> rows;
  final String Function(ShopJson) nameOf;
  final int Function(ShopJson) availableOf;
  final String Function(ShopJson) detailOf;
  final ValueChanged<ShopJson> onSelected;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 6),
    constraints: const BoxConstraints(maxHeight: 280),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(10),
      boxShadow: const [
        BoxShadow(
          color: Color(0x12000000),
          blurRadius: 10,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.length > 3)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
            child: Text(
              '${rows.length} matching items',
              style: const TextStyle(
                color: AppColors.muted,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        Flexible(
          child: ListView.separated(
            key: ValueKey('sale-search-results-$query'),
            primary: false,
            shrinkWrap: rows.length <= 3,
            padding: EdgeInsets.zero,
            itemCount: rows.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final item = rows[index];
              return ListTile(
                key: ValueKey('shop-sale-item-option-${item['id']}'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                title: Text(
                  nameOf(item),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                subtitle: Wrap(
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    Text(
                      detailOf(item),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text('${availableOf(item)} available'),
                    Text('${_money(item['sellingPrice'])} each'),
                  ],
                ),
                onTap: () => onSelected(item),
              );
            },
          ),
        ),
      ],
    ),
  );
}

Future<String?> _showShopReasonDialog(
  BuildContext context, {
  required String title,
  required String label,
  String? hint,
  required String submitText,
  required int maxLength,
}) {
  final form = GlobalKey<FormState>();
  String? reason;
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Form(
        key: form,
        child: TextFormField(
          autofocus: true,
          maxLength: maxLength,
          maxLines: 3,
          decoration: InputDecoration(labelText: label, hintText: hint),
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: (value) =>
              _required(value) == null ? null : 'Enter a reason',
          onSaved: (value) => reason = value?.trim(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Back'),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState?.validate() != true) return;
            form.currentState!.save();
            Navigator.pop(dialogContext, reason);
          },
          child: Text(submitText),
        ),
      ],
    ),
  );
}

String? _required(dynamic value) =>
    value == null || '$value'.trim().isEmpty ? 'Required' : null;
String? _moneyValidator(String? value) =>
    value == null || double.tryParse(value) == null || double.parse(value) < 0
    ? 'Enter a valid amount'
    : null;
String? _positiveMoneyValidator(String? value) =>
    value == null || double.tryParse(value) == null || double.parse(value) <= 0
    ? 'Enter an amount above zero'
    : null;
String? _wholeNumberValidator(String? value) =>
    value == null || int.tryParse(value) == null || int.parse(value) < 0
    ? 'Enter a whole number'
    : null;
String? _positiveWholeNumberValidator(String? value) =>
    value == null || int.tryParse(value) == null || int.parse(value) <= 0
    ? 'Enter a number above zero'
    : null;
String _ymd(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
void _errorSnack(BuildContext context, Object error) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text('$error')));
