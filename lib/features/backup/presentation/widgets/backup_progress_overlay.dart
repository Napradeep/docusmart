import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../domain/backup_models.dart';

/// Blocks input while a backup operation is in progress.
class BackupProgressOverlay extends StatelessWidget {
  const BackupProgressOverlay({
    super.key,
    required this.progress,
    this.onCancel,
  });

  final BackupProgress progress;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final label = switch (progress.stage) {
      BackupStage.preparing => 'Preparing backup…',
      BackupStage.packing => 'Creating backup…',
      BackupStage.saving => 'Choose where to save the backup…',
      BackupStage.reading => 'Reading backup…',
      BackupStage.verifying => 'Checking every file…',
      BackupStage.restoring => 'Restoring…',
    };
    final fraction = progress.fraction;
    return Positioned.fill(
      child: ColoredBox(
        color: context.colors.scrim.withValues(alpha: 0.32),
        child: Center(
          child: Card(
            margin: const EdgeInsets.all(AppSpacing.xl),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: context.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.lg),
                  LinearProgressIndicator(value: fraction),
                  if (fraction != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text('${(fraction * 100).round()}%'),
                  ],
                  if (progress.stage == BackupStage.restoring)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: Text(
                        'Keep DocuSmart open until this finishes.',
                        style: context.textTheme.bodySmall,
                      ),
                    ),
                  if (onCancel != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    TextButton(onPressed: onCancel, child: const Text('Stop')),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
