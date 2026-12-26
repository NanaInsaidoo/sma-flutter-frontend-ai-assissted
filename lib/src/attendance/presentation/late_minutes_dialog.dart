import 'package:flutter/material.dart';

class LateMinutesDialog extends StatefulWidget {
  const LateMinutesDialog({
    super.key,
    required this.title,
    required this.initialMinutes,
  });

  final String title;
  final int initialMinutes;

  @override
  State<LateMinutesDialog> createState() => _LateMinutesDialogState();
}

class _LateMinutesDialogState extends State<LateMinutesDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final initialValue = widget.initialMinutes > 0
        ? '${widget.initialMinutes}'
        : '5';
    _controller = TextEditingController(text: initialValue)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: initialValue.length,
      );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final minutes = int.tryParse(_controller.text);
    if (minutes == null || minutes <= 0) return;
    Navigator.pop(context, minutes);
  }

  @override
  Widget build(BuildContext context) {
    final minutes = int.tryParse(_controller.text) ?? 0;
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: SizedBox(
        width: 390,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('late-minutes'),
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Minutes late',
                suffixText: 'minutes',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [5, 10, 15, 30]
                  .map(
                    (value) => ActionChip(
                      label: Text('$value min'),
                      onPressed: () =>
                          setState(() => _controller.text = '$value'),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: minutes > 0 ? _confirm : null,
          child: const Text('Mark late'),
        ),
      ],
    );
  }
}
