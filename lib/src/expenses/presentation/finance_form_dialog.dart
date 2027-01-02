import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class FinanceFormDialog extends StatelessWidget {
  const FinanceFormDialog({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    required this.primaryLabel,
    required this.onPrimary,
    this.width = 560,
    this.primaryKey,
    this.secondaryLabel = 'Cancel',
    this.onDismiss,
    this.showSecondaryAction = true,
    this.persistentActions = const [],
    this.actionsAtTop = false,
    this.purchaseStyle = false,
  });

  final bool purchaseStyle;
  final String title;
  final String subtitle;
  final Widget child;
  final String? primaryLabel;
  final Key? primaryKey;
  final VoidCallback? onPrimary;
  final String secondaryLabel;
  final VoidCallback? onDismiss;
  final bool showSecondaryAction;
  final List<Widget> persistentActions;
  final bool actionsAtTop;
  final double width;

  @override
  Widget build(BuildContext context) {
    final primaryButton = primaryLabel == null
        ? null
        : FilledButton(
            key: primaryKey,
            onPressed: onPrimary,
            style: FilledButton.styleFrom(
              backgroundColor: purchaseStyle
                  ? const Color(0xFF16776A)
                  : AppColors.green,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(purchaseStyle ? 24 : 12),
              ),
            ),
            child: Text(primaryLabel!),
          );
    final hasActions =
        primaryButton != null ||
        showSecondaryAction ||
        persistentActions.isNotEmpty;
    final actions = Container(
      color: purchaseStyle ? Colors.white : null,
      padding: purchaseStyle
          ? const EdgeInsets.all(14)
          : const EdgeInsets.fromLTRB(24, 14, 24, 16),
      child: Wrap(
        alignment: purchaseStyle
            ? WrapAlignment.spaceBetween
            : actionsAtTop
            ? WrapAlignment.start
            : WrapAlignment.end,
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (actionsAtTop && primaryButton != null) primaryButton,
          ...persistentActions,
          if (showSecondaryAction)
            OutlinedButton(
              onPressed: onDismiss ?? () => Navigator.pop(context),
              child: Text(secondaryLabel),
            ),
          if (!actionsAtTop && primaryButton != null) primaryButton,
        ],
      ),
    );
    final mobile = purchaseStyle && MediaQuery.sizeOf(context).width < 600;
    final theme = Theme.of(context);
    final content = purchaseStyle
        ? Theme(
            data: theme.copyWith(
              inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                fillColor: Colors.white,
                filled: true,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                hintStyle: const TextStyle(
                  color: Color(0xFF62716E),
                  fontSize: 14,
                ),
              ),
            ),
            child: child,
          )
        : child;
    return Dialog(
      clipBehavior: purchaseStyle ? Clip.antiAlias : Clip.none,
      backgroundColor: purchaseStyle ? const Color(0xFFF4F7F6) : null,
      insetPadding: mobile
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(mobile ? 0 : 18),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width,
          maxHeight: mobile ? double.infinity : 760,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: purchaseStyle ? Colors.white : null,
              padding: purchaseStyle
                  ? const EdgeInsets.fromLTRB(16, 12, 8, 12)
                  : const EdgeInsets.fromLTRB(24, 20, 14, 16),
              child: Row(
                crossAxisAlignment: purchaseStyle
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 20,
                            fontWeight: purchaseStyle
                                ? FontWeight.w600
                                : FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: purchaseStyle ? 13 : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: onDismiss ?? () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (actionsAtTop && hasActions) ...[
              actions,
              const Divider(height: 1),
            ],
            Flexible(
              child: SingleChildScrollView(
                padding: purchaseStyle
                    ? const EdgeInsets.all(16)
                    : const EdgeInsets.fromLTRB(24, 18, 24, 18),
                child: content,
              ),
            ),
            if (!actionsAtTop && hasActions) ...[
              const Divider(height: 1),
              actions,
            ],
          ],
        ),
      ),
    );
  }
}
