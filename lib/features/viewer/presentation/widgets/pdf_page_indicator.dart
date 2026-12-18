import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';

/// Displays the current PDF page and opens page navigation when tapped.
class PdfPageIndicator extends StatelessWidget {
  const PdfPageIndicator({
    super.key,
    required this.page,
    required this.pageCount,
    required this.onTap,
  });

  final int page;
  final int pageCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.inverseSurface.withValues(alpha: 0.85),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          child: Text(
            '$page / $pageCount',
            style: context.textTheme.labelLarge?.copyWith(
              color: context.colors.onInverseSurface,
            ),
          ),
        ),
      ),
    );
  }
}
