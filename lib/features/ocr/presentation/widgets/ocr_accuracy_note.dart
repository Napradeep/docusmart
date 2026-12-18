import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';

class OcrAccuracyNote extends StatelessWidget {
  const OcrAccuracyNote({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: context.colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, color: context.colors.primary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                'Accuracy depends on image quality. Sharp, well-lit, '
                'straight pages work best; check the text before you use '
                'it. Tamil takes longer than English. Everything runs on '
                'this device.',
                style: context.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
