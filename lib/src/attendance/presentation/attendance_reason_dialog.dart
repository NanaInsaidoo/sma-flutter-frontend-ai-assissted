import 'package:flutter/material.dart';

class AttendanceReasonDialog extends StatefulWidget {
  const AttendanceReasonDialog({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.label,
    required this.actionLabel,
    this.warning,
    this.helper,
    this.fieldKey,
    this.confirmKey,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String label;
  final String actionLabel;
  final String? warning;
  final String? helper;
  final Key? fieldKey;
  final Key? confirmKey;

  @override
  State<AttendanceReasonDialog> createState() => _AttendanceReasonDialogState();
}

class _AttendanceReasonDialogState extends State<AttendanceReasonDialog> {
  final _controller = TextEditingController();
  String? _validation;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: Icon(widget.icon, color: widget.iconColor),
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.warning?.isNotEmpty == true) ...[
              Text(widget.warning!),
              const SizedBox(height: 16),
            ],
            TextField(
              key: widget.fieldKey,
              controller: _controller,
              autofocus: true,
              maxLength: 1000,
              maxLines: 3,
              onChanged: (value) {
                if (_validation != null && value.trim().length >= 5) {
                  setState(() => _validation = null);
                }
              },
              decoration: InputDecoration(
                labelText: widget.label,
                helperText: widget.helper,
                errorText: _validation,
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
        FilledButton(
          key: widget.confirmKey,
          onPressed: () {
            final value = _controller.text.trim();
            if (value.length < 5) {
              setState(() => _validation = 'Enter a clear reason.');
              return;
            }
            Navigator.pop(context, value);
          },
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}
