import 'package:flutter/material.dart';

class StockReceiptFields extends StatefulWidget {
  const StockReceiptFields({
    super.key,
    required this.expectedQuantity,
    required this.onConfirmedQuantityChanged,
    this.quantityKey = const ValueKey('stock-receipt-quantity'),
    this.enabled = true,
    this.autofocus = false,
  });

  final int expectedQuantity;
  final ValueChanged<int?> onConfirmedQuantityChanged;
  final Key quantityKey;
  final bool enabled;
  final bool autofocus;

  @override
  State<StockReceiptFields> createState() => _StockReceiptFieldsState();
}

class _StockReceiptFieldsState extends State<StockReceiptFields> {
  final _quantity = TextEditingController();
  final _quantityFocus = FocusNode();
  bool _quantityEdited = false;
  bool _possessionConfirmed = false;
  int? _lastConfirmedQuantity;

  int? get _count => int.tryParse(_quantity.text, radix: 10);

  bool get _countMatches =>
      (_count ?? 0) > 0 && _count == widget.expectedQuantity;

  String? get _quantityError {
    if (!_quantityEdited || _countMatches) return null;
    if ((_count ?? 0) <= 0) return 'Enter a number above zero';
    return 'Received quantity must be exactly ${widget.expectedQuantity}';
  }

  void _notify() {
    final confirmedQuantity = _possessionConfirmed && _countMatches
        ? _count
        : null;
    if (confirmedQuantity == _lastConfirmedQuantity) return;
    _lastConfirmedQuantity = confirmedQuantity;
    widget.onConfirmedQuantityChanged(confirmedQuantity);
  }

  @override
  void dispose() {
    _quantity.dispose();
    _quantityFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text.rich(
        TextSpan(
          text: 'Expected quantity: ',
          children: [
            TextSpan(
              text: '${widget.expectedQuantity}',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: widget.quantityKey,
        controller: _quantity,
        focusNode: _quantityFocus,
        autofocus: widget.autofocus,
        enabled: widget.enabled,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Quantity physically received',
          errorText: _quantityError,
          // Keep the field and checkbox in place as validation changes.
          helperText: _quantityError == null ? ' ' : null,
          suffixIcon: _countMatches
              ? Icon(
                  Icons.check_circle_outline,
                  color: Theme.of(context).colorScheme.primary,
                  semanticLabel: 'Quantity matches',
                )
              : null,
        ),
        onChanged: (_) {
          setState(() => _quantityEdited = true);
          _notify();
        },
      ),
      const SizedBox(height: 8),
      CheckboxListTile(
        key: const ValueKey('stock-receipt-possession'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text(
          'I confirm that these items are physically in my possession.',
        ),
        value: _possessionConfirmed,
        onChanged: widget.enabled
            ? (value) {
                setState(() => _possessionConfirmed = value == true);
                _notify();
              }
            : null,
      ),
    ],
  );
}

class StockReceiptConfirmationDialog extends StatefulWidget {
  const StockReceiptConfirmationDialog({
    super.key,
    required this.description,
    required this.expectedQuantity,
    required this.confirmKey,
  });

  final String description;
  final int expectedQuantity;
  final Key confirmKey;

  @override
  State<StockReceiptConfirmationDialog> createState() =>
      _StockReceiptConfirmationDialogState();
}

class _StockReceiptConfirmationDialogState
    extends State<StockReceiptConfirmationDialog> {
  int? _confirmedQuantity;
  bool _closing = false;

  void _close([int? quantity]) {
    if (_closing) return;
    _closing = true;
    Navigator.pop(context, quantity);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Confirm stock received?'),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.description,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          const Text(
            'Confirm only after you have physically received and counted this stock. You will become responsible for it after confirmation.',
          ),
          const SizedBox(height: 16),
          StockReceiptFields(
            expectedQuantity: widget.expectedQuantity,
            autofocus: true,
            onConfirmedQuantityChanged: (value) =>
                setState(() => _confirmedQuantity = value),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: _close, child: const Text('Back')),
      FilledButton(
        key: widget.confirmKey,
        onPressed: _confirmedQuantity == null
            ? null
            : () => _close(_confirmedQuantity),
        child: const Text('Yes, confirm receipt'),
      ),
    ],
  );
}
