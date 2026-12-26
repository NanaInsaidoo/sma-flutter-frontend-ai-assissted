import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Highlights an amount or balance that staff need to verify before acting.
class ShopReviewSummary extends StatelessWidget {
  const ShopReviewSummary({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
  });

  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.greenSoft,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

/// Emphasizes a quantity or price within a short, readable line of text.
class ShopReviewText extends StatelessWidget {
  const ShopReviewText({
    super.key,
    required this.value,
    this.prefix = '',
    this.suffix = '',
    this.valueSize = 20,
  });

  final String value;
  final String prefix;
  final String suffix;
  final double valueSize;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: prefix,
      children: [
        TextSpan(
          text: value,
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w800,
            fontSize: valueSize,
          ),
        ),
        if (suffix.isNotEmpty) TextSpan(text: suffix),
      ],
    ),
    style: Theme.of(context).textTheme.bodyMedium,
  );
}
