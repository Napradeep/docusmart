import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../bloc/vault_items_bloc.dart';

class VaultBusyOverlay extends StatelessWidget {
  const VaultBusyOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<VaultItemsBloc>().state;
    final task = state.task;
    // Sharing shows the system sheet; no overlay needed.
    if (task == null || task == VaultTask.sharing) {
      return const SizedBox.shrink();
    }
    final progress = state.progress;
    final label = switch (task) {
      VaultTask.adding when progress != null && progress.total > 0 =>
        'Encrypting ${progress.done} of ${progress.total}…',
      VaultTask.adding => 'Choose files to add…',
      VaultTask.moving => 'Moving files into the vault…',
      VaultTask.restoring => 'Moving to the library…',
      VaultTask.deleting => 'Deleting…',
      VaultTask.sharing => '',
    };
    return Positioned.fill(
      child: ColoredBox(
        color: context.colors.scrim.withValues(alpha: 0.32),
        child: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    value: progress != null && progress.total > 0
                        ? progress.done / progress.total
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(label, textAlign: TextAlign.center),
                  if (task == VaultTask.adding && progress != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    TextButton(
                      onPressed: () => context.read<VaultItemsBloc>().add(
                        const VaultAddCancelled(),
                      ),
                      child: const Text('Cancel'),
                    ),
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
