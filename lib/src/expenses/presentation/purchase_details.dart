part of 'expenses_screen.dart';

class _PurchaseHeading extends StatelessWidget {
  const _PurchaseHeading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
    ),
  );
}

class _PurchaseLabel extends StatelessWidget {
  const _PurchaseLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

class _FundingOption extends StatelessWidget {
  const _FundingOption({
    required this.source,
    required this.selected,
    required this.emergency,
    required this.onChanged,
  });

  final _FundingSource source;
  final _FundingSource? selected;
  final bool emergency;
  final ValueChanged<_FundingSource?> onChanged;

  @override
  Widget build(BuildContext context) {
    final active = source == selected;
    return Material(
      color: active ? const Color(0xFFF0F5F3) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: active ? const Color(0xFF52776E) : const Color(0xFFD0DCD9),
          width: 1.5,
        ),
      ),
      child: RadioListTile<_FundingSource>(
        value: source,
        groupValue: selected,
        onChanged: onChanged,
        activeColor: const Color(0xFF16776A),
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        dense: true,
        title: Text(
          source.label,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          source == _FundingSource.pettyCash
              ? 'Cash or MoMo float'
              : emergency
              ? 'Pay the supplier and record the expense for formal approval.'
              : 'You receive the money and pay the supplier',
          style: const TextStyle(fontSize: 13, color: Color(0xFF405B55)),
        ),
      ),
    );
  }
}

const _purchaseCategories = [
  'Supplies',
  'Teaching Materials',
  'Repairs & Maintenance',
  'Utilities',
  'Transport',
  'Food & Refreshments',
  'Medical / Emergency',
  'Administration',
  'Other',
];

class _PurchaseLine {
  _PurchaseLine({
    this.name = '',
    this.quantity = '1',
    this.price = '',
    this.reference = '',
    this.category = '',
  });

  factory _PurchaseLine.fromItem(Map<String, dynamic> item) => _PurchaseLine(
    name: _asText(item['name']),
    category: _asText(item['category']),
    quantity: _asText(item['quantity']),
    price: _amountInput(_asDouble(item['unitPrice'])),
  );

  factory _PurchaseLine.fromDraft(Map<String, dynamic> item) => _PurchaseLine(
    name: item['name'] as String? ?? '',
    category: item['category'] as String? ?? '',
    quantity: item['quantity'] as String? ?? '',
    price: item['unitPrice'] as String? ?? '',
  );

  factory _PurchaseLine.fromReceipt(Map<String, dynamic> receipt) =>
      _PurchaseLine(
        name: _asText(receipt['vendor']),
        reference: _asText(receipt['reference']),
        price: _amountInput(_asDouble(receipt['amount'])),
      );

  String name;
  String quantity;
  String price;
  String reference;
  String category;

  int get units => int.tryParse(quantity.trim()) ?? 0;
  int get unitCents {
    final value = price.trim();
    if (!RegExp(r'^\d{1,12}(?:\.\d{1,2})?$').hasMatch(value)) return 0;
    final parts = value.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  }

  int get cents => units < 1 || units > 999999 ? 0 : units * unitCents;
  String get itemLabel =>
      '$name · $units × ${_money(unitCents / 100)}'
      '${category.isEmpty ? '' : ' · $category'}';
  String get receiptLabel => '$name · $reference';
  Map<String, dynamic> get draftItem => {
    'name': name,
    'category': category,
    'quantity': quantity,
    'unitPrice': price,
  };

  Map<String, dynamic> get item => {
    'name': name.trim(),
    'category': category,
    'quantity': units,
    'unitPrice': unitCents / 100,
  };
  Map<String, dynamic> get receipt => {
    'vendor': name.trim(),
    'reference': reference.trim(),
    'amount': unitCents / 100,
  };

  bool matches(_PurchaseLine other) =>
      name.trim() == other.name.trim() &&
      category == other.category &&
      units == other.units &&
      unitCents == other.unitCents;
}

class _PurchaseDetails {
  const _PurchaseDetails({
    this.items = const [],
    this.receipts = const [],
    this.draftItems = const [],
    this.reason = '',
  });

  factory _PurchaseDetails.fromJson(dynamic value) {
    final data = _asMap(value);
    return _PurchaseDetails(
      items: _pageContent(
        data['items'],
      ).map((line) => _PurchaseLine.fromItem(_asMap(line))).toList(),
      draftItems: _pageContent(
        data['draftItems'],
      ).map((line) => _PurchaseLine.fromDraft(_asMap(line))).toList(),
      receipts: _pageContent(
        data['receipts'],
      ).map((line) => _PurchaseLine.fromReceipt(_asMap(line))).toList(),
      reason: _asText(data['changeReason']),
    );
  }

  final List<_PurchaseLine> items;
  final List<_PurchaseLine> receipts;
  final List<_PurchaseLine> draftItems;
  final String reason;

  String get title {
    final first = items.first.name.trim();
    return items.length == 1 ? first : '$first + ${items.length - 1} more';
  }

  String get category {
    if (items.isEmpty) return '';
    final first = items.first.category;
    return items.every((item) => item.category == first)
        ? first
        : 'Mixed categories';
  }

  bool get hasDetails =>
      items.isNotEmpty || receipts.isNotEmpty || reason.isNotEmpty;

  Map<String, dynamic> toJson() => {
    if (items.isNotEmpty) 'items': items.map((line) => line.item).toList(),
    if (receipts.isNotEmpty)
      'receipts': receipts.map((line) => line.receipt).toList(),
    if (reason.isNotEmpty) 'changeReason': reason,
  };

  bool changedFrom(_PurchaseDetails estimate) {
    if (estimate.items.isEmpty) return false;
    if (items.length != estimate.items.length) return true;
    for (var i = 0; i < items.length; i++) {
      if (!items[i].matches(estimate.items[i])) return true;
    }
    return false;
  }

  List<Widget> get rows => [
    for (final line in items)
      _InfoRow(line.itemLabel, _money(line.cents / 100)),
    if (receipts.isNotEmpty) const Text('Supplier receipts'),
    for (final receipt in receipts)
      _InfoRow(receipt.receiptLabel, _money(receipt.cents / 100)),
    if (reason.isNotEmpty) _InfoRow('Reason for changes', reason),
  ];
}

List<_PurchaseLine> _purchaseLinesFor(_RequisitionRecord? request) {
  if (request == null) return [_PurchaseLine()];
  if (request.purchase.draftItems.isNotEmpty) {
    return [
      for (final line in request.purchase.draftItems)
        _PurchaseLine.fromDraft(line.draftItem),
    ];
  }
  final category = request.category == 'Uncategorised' ? '' : request.category;
  if (request.purchase.items.isEmpty) {
    return [
      _PurchaseLine(
        name: request.title,
        price: _amountInput(request.requestedAmount),
        category: category,
      ),
    ];
  }
  return [
    for (final item in request.purchase.items)
      _PurchaseLine.fromItem(item.item)
        ..category = item.category.isEmpty ? category : item.category,
  ];
}

int _purchaseTotal(List<_PurchaseLine> lines) =>
    lines.fold(0, (total, line) => total + line.cents);

class _OptionalApprovalNote extends StatelessWidget {
  const _OptionalApprovalNote({
    this.initialValue = '',
    required this.onChanged,
  });

  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: const Text('Add approval note'),
    maintainState: true,
    children: [
      TextFormField(
        initialValue: initialValue,
        minLines: 2,
        maxLines: 4,
        onChanged: onChanged,
        decoration: const InputDecoration(hintText: 'Optional note'),
      ),
    ],
  );
}

class _RequisitionApprovalReview extends StatelessWidget {
  const _RequisitionApprovalReview(this.request);

  final _RequisitionRecord request;

  @override
  Widget build(BuildContext context) {
    final items = request.purchase.items;
    final purpose = request.notes.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DialogSummary(
          title: 'Amount requested',
          value: _money(request.requestedAmount),
          subtitle: request.fundingSource.label,
        ),
        const SizedBox(height: 8),
        _InfoRow('Requested by', request.requestedBy),
        if (request.fundingSource == _FundingSource.pettyCash)
          _InfoRow(
            'Reserve from',
            (request.pettyCashPocket ?? _PaymentChannel.floatCash).label,
          ),
        if (request.payee != 'Not provided')
          _InfoRow('Vendor / payee', request.payee),
        if (purpose.isNotEmpty &&
            purpose.toLowerCase() != request.title.trim().toLowerCase()) ...[
          const SizedBox(height: 4),
          Text(purpose, style: const TextStyle(color: AppColors.muted)),
        ],
        if (items.isNotEmpty) ...[
          const SizedBox(height: 16),
          _PurchaseItemList(
            title: 'Requested items (${items.length})',
            items: items,
          ),
        ],
      ],
    );
  }
}

class _PurchaseItemList extends StatelessWidget {
  const _PurchaseItemList({
    required this.title,
    required this.items,
    this.showTotal = false,
  });

  final String title;
  final List<_PurchaseLine> items;
  final bool showTotal;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: _PurchaseHeading(title)),
          if (showTotal)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _money(_purchaseTotal(items) / 100),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  color: AppColors.green,
                ),
              ),
            ),
        ],
      ),
      for (final item in items) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${item.units} × ${_money(item.unitCents / 100)}'
                      '${item.category.isEmpty ? '' : ' · ${item.category}'}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                _money(item.cents / 100),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        if (item != items.last) const Divider(height: 1),
      ],
    ],
  );
}

String _formatPercentage(double value) =>
    value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

class _SpendVariance {
  const _SpendVariance({
    required this.actualCents,
    required this.approvedCents,
    required this.tolerance,
    required this.complete,
  });

  final int actualCents;
  final int approvedCents;
  final double tolerance;
  final bool complete;

  int get difference => actualCents - approvedCents;
  bool get hasDifference => difference != 0;

  // Match the finance service's two-decimal, half-up percentage before
  // comparing it with the school's tolerance.
  double get percentage => approvedCents <= 0
      ? 0
      : (difference.abs() * 10000 / approvedCents).round() / 100;

  bool get requiresReview => hasDifference && percentage > tolerance;

  Color get color {
    if (!complete) return AppColors.muted;
    if (!hasDifference) return AppColors.green;
    return requiresReview ? AppColors.red : const Color(0xFF8A5100);
  }

  String get message {
    if (!complete) return 'Enter a quantity and unit price for each item.';
    if (!hasDifference) return 'Matches the approved amount.';
    final direction = difference > 0 ? 'above' : 'below';
    final outcome = requiresReview
        ? 'Variance review required.'
        : 'Within the ${_formatPercentage(tolerance)}% tolerance.';
    return '${_money(difference.abs() / 100)} $direction approval '
        '(${_formatPercentage(percentage)}%). $outcome';
  }
}

class _LiveSpendVariance extends StatelessWidget {
  const _LiveSpendVariance(this.variance);

  final _SpendVariance variance;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Variance check. ${variance.message}',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Variance check',
            style: TextStyle(
              color: variance.color,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              variance.message,
              key: const ValueKey('actual-spend-variance'),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, color: AppColors.text),
            ),
          ),
        ],
      ),
    );
  }
}

class _PurchaseTotal extends StatelessWidget {
  const _PurchaseTotal({required this.amount, required this.label});
  final double amount;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
        Text(
          _money(amount),
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: AppColors.green,
          ),
        ),
      ],
    );
  }
}

class _PurchaseEditor extends StatefulWidget {
  const _PurchaseEditor({
    required this.lines,
    required this.onChange,
    this.receipts = false,
    this.expectedCents,
  });

  final List<_PurchaseLine> lines;
  final VoidCallback onChange;
  final bool receipts;
  final int? expectedCents;

  @override
  State<_PurchaseEditor> createState() => _PurchaseEditorState();
}

class _PurchaseEditorState extends State<_PurchaseEditor> {
  List<_PurchaseLine> get lines => widget.lines;
  bool get receipts => widget.receipts;
  late _PurchaseLine? active = lines.length == 1
      ? lines.first
      : lines
            .where(
              (line) =>
                  line.name.trim().isEmpty ||
                  line.category.isEmpty ||
                  line.units < 1 ||
                  line.units > 999999 ||
                  line.unitCents <= 0,
            )
            .firstOrNull;
  bool showErrors = false;

  String? _referenceError(_PurchaseLine line) {
    if (line.reference.trim().isEmpty) return 'Enter a receipt number.';
    final repeated = lines.any(
      (other) =>
          other != line &&
          other.name.trim().toLowerCase() == line.name.trim().toLowerCase() &&
          other.reference.trim().toLowerCase() ==
              line.reference.trim().toLowerCase(),
    );
    return repeated ? 'Receipt already included.' : null;
  }

  void _edit(_PurchaseLine? next, {bool add = false}) {
    final current = active;
    if (current != null &&
        (current.name.trim().isEmpty ||
            current.units < 1 ||
            current.units > 999999 ||
            current.unitCents <= 0 ||
            (receipts
                ? _referenceError(current) != null
                : current.category.isEmpty))) {
      setState(() => showErrors = true);
      return;
    }
    setState(() {
      showErrors = false;
      active = add ? _PurchaseLine() : next;
      if (add) lines.add(active!);
    });
    if (add) widget.onChange();
    if (active != null) {
      final editorKey = GlobalObjectKey(active!);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final editor = editorKey.currentContext;
        if (editor != null) {
          Scrollable.ensureVisible(
            editor,
            alignment: .1,
            duration: const Duration(milliseconds: 180),
          );
        }
      });
    }
  }

  void _remove(_PurchaseLine line) {
    setState(() {
      lines.remove(line);
      if (active == line) active = null;
      showErrors = false;
    });
    widget.onChange();
  }

  Widget _amountFields(_PurchaseLine line) {
    final validation = showErrors
        ? AutovalidateMode.always
        : AutovalidateMode.disabled;
    final price = TextFormField(
      key: ValueKey(receipts ? 'purchase-receipt-amount' : 'purchase-price'),
      maxLength: 32,
      initialValue: line.price,
      autovalidateMode: validation,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        hintText: '0.00',
        counterText: '',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      ),
      validator: (_) => line.unitCents <= 0
          ? 'Enter a positive amount with up to 2 decimals.'
          : null,
      onChanged: (value) {
        line.price = value;
        widget.onChange();
      },
    );
    if (receipts) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Column(
              children: [
                const _PurchaseLabel('Receipt number'),
                TextFormField(
                  key: const ValueKey('purchase-reference'),
                  initialValue: line.reference,
                  autovalidateMode: validation,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    hintText: 'e.g. A-10',
                    counterText: '',
                  ),
                  validator: (_) => _referenceError(line),
                  onChanged: (value) {
                    line.reference = value;
                    widget.onChange();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Column(
              children: [const _PurchaseLabel('Amount (GH¢)'), price],
            ),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: Column(
                children: [
                  const _PurchaseLabel('Qty'),
                  TextFormField(
                    key: const ValueKey('purchase-quantity'),
                    maxLength: 32,
                    initialValue: line.quantity,
                    autovalidateMode: validation,
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 14,
                      ),
                    ),
                    keyboardType: TextInputType.number,
                    validator: (_) => line.units < 1 || line.units > 999999
                        ? 'Enter 1–999999.'
                        : null,
                    onChanged: (value) {
                      line.quantity = value;
                      widget.onChange();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: Column(
                children: [
                  _PurchaseLabel(
                    constraints.maxWidth < 275
                        ? 'Unit price'
                        : 'Unit price (GH¢)',
                  ),
                  price,
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 4,
              child: Padding(
                padding: const EdgeInsets.only(top: 24),
                child: SizedBox(
                  height: 48,
                  child: FittedBox(
                    alignment: Alignment.centerRight,
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'GH¢${(line.cents / 100).toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _purchaseTotal(lines);
    final expectedCents = widget.expectedCents;
    final mismatch = expectedCents != null && total != expectedCents;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in lines)
          if (line != active)
            Row(
              key: ObjectKey(line),
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _edit(line),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              receipts ? line.receiptLabel : line.itemLabel,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _money(line.cents / 100),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: receipts ? 'Edit receipt' : 'Edit item',
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () => _edit(line),
                ),
                if (receipts || lines.length > 1)
                  IconButton(
                    tooltip: receipts ? 'Remove receipt' : 'Remove item',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => _remove(line),
                  ),
              ],
            )
          else
            Container(
              key: GlobalObjectKey(line),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFD0DCD9)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _PurchaseLabel(receipts ? 'Supplier' : 'Item'),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: ValueKey(
                            receipts
                                ? 'purchase-supplier'
                                : 'purchase-item-name',
                          ),
                          initialValue: line.name,
                          autofocus:
                              line.name.isEmpty &&
                              (receipts || lines.length > 1),
                          autovalidateMode: showErrors
                              ? AutovalidateMode.always
                              : AutovalidateMode.disabled,
                          maxLength: receipts ? 255 : 120,
                          decoration: InputDecoration(
                            hintText: receipts ? 'Supplier name' : 'e.g. Yam',
                            counterText: '',
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Enter a name.'
                              : null,
                          onChanged: (value) {
                            line.name = value;
                            widget.onChange();
                          },
                        ),
                      ),
                      if (receipts || lines.length > 1)
                        IconButton(
                          tooltip: receipts ? 'Remove receipt' : 'Remove item',
                          onPressed: () => _remove(line),
                          icon: const Icon(Icons.close),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (!receipts) ...[
                    const _PurchaseLabel('Category'),
                    DropdownButtonFormField<String>(
                      key: const ValueKey('purchase-category'),
                      value: line.category.isEmpty ? null : line.category,
                      isExpanded: true,
                      decoration: const InputDecoration(),
                      hint: const Text('Select category'),
                      autovalidateMode: showErrors
                          ? AutovalidateMode.always
                          : AutovalidateMode.disabled,
                      validator: (value) =>
                          value == null ? 'Select a category.' : null,
                      items: [
                        for (final category in {
                          ..._purchaseCategories,
                          if (line.category.isNotEmpty) line.category,
                        })
                          DropdownMenuItem(
                            value: category,
                            child: Text(category),
                          ),
                      ],
                      onChanged: (value) {
                        line.category = value ?? '';
                        widget.onChange();
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  _amountFields(line),
                ],
              ),
            ),
        if (receipts && lines.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Receipts total ${_money(total / 100)}'
            '${mismatch ? ' · Must match ${_money(expectedCents / 100)}' : ''}',
            style: TextStyle(
              color: mismatch ? AppColors.red : AppColors.green,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (active != null)
              TextButton(
                onPressed: () => _edit(null),
                child: const Text('Done'),
              ),
            TextButton.icon(
              style: TextButton.styleFrom(
                minimumSize: Size(active == null ? double.infinity : 0, 44),
                side: const BorderSide(color: Color(0xFF16776A)),
                foregroundColor: const Color(0xFF16776A),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: lines.length >= 100
                  ? null
                  : () => _edit(null, add: true),
              icon: const Icon(Icons.add),
              label: Text(receipts ? 'Add receipt' : 'Add item'),
            ),
          ],
        ),
      ],
    );
  }
}
