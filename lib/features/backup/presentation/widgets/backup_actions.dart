import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/byte_size_extension.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/extensions/date_format_extension.dart';
import '../../../../shared/widgets/dialogs.dart';
import '../../domain/backup_models.dart';
import '../bloc/backup_bloc.dart';
import 'backup_note.dart';

String backupPlural(int count, String singular, String plural) =>
    '$count ${count == 1 ? singular : plural}';

class BackupCreateCard extends StatelessWidget {
  const BackupCreateCard({super.key});

  @override
  Widget build(BuildContext context) {
    final busy = context.select((BackupBloc bloc) => bloc.state.isBusy);
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Back up', style: context.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Saves your documents, folders, stars, recognised text, '
              'vault and settings in one ZIP file. You choose where to save it.',
            ),
            const BackupNote(
              Icons.info_outline_rounded,
              'Items in the recycle bin are not included.',
            ),
            const BackupNote(
              Icons.warning_amber_rounded,
              'Documents in the backup are not encrypted; vault files stay '
              'encrypted. Keep the backup somewhere safe.',
              warning: true,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              onPressed: busy
                  ? null
                  : () => context.read<BackupBloc>().add(
                      const BackupCreateRequested(),
                    ),
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Create backup'),
            ),
          ],
        ),
      ),
    );
  }
}

class BackupRestoreCard extends StatelessWidget {
  const BackupRestoreCard({super.key});

  @override
  Widget build(BuildContext context) {
    final busy = context.select((BackupBloc bloc) => bloc.state.isBusy);
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Restore', style: context.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Adds the contents of a DocuSmart backup. Nothing on this '
              'device is replaced: documents you already have are skipped. '
              'The backup is checked completely before anything changes.',
            ),
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () => context.read<BackupBloc>().add(
                      const RestorePickRequested(),
                    ),
              icon: const Icon(Icons.restore_rounded),
              label: const Text('Restore from backup'),
            ),
          ],
        ),
      ),
    );
  }
}

class BackupPreviewCard extends StatelessWidget {
  const BackupPreviewCard({super.key, required this.preview});

  final BackupPreview preview;

  Future<void> _confirmRestore(BuildContext context) async {
    final bloc = context.read<BackupBloc>();
    final confirmed = await showConfirmDialog(
      context,
      title: 'Restore this backup?',
      message:
          'Documents and folders from the backup are added to your library. '
          'Nothing already on this device is replaced.',
      confirmLabel: 'Restore',
    );
    if (confirmed) bloc.add(const RestoreConfirmed());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<BackupBloc>().state;
    final vaultNote = switch (preview.vaultMode) {
      VaultRestoreMode.none => null,
      VaultRestoreMode.restoreVault =>
        'The vault is restored as it was. Open it '
            'with the PIN or recovery key it had when the backup was made.',
      VaultRestoreMode.addToVault =>
        'Vault files missing on this device are added to your vault.',
      VaultRestoreMode.differentVault =>
        'This device has a different vault, so '
            'vault files are not restored. To restore them, erase this vault first.',
    };
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.verified_outlined, color: context.colors.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Backup checked',
                    style: context.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              preview.fileName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              'Made ${preview.createdAt.formatDateTime(context)} · '
              '${preview.totalBytes.toReadableSize()}',
              style: context.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(backupPlural(preview.documentCount, 'document', 'documents')),
            Text(backupPlural(preview.folderCount, 'folder', 'folders')),
            if (preview.ocrPageCount > 0)
              Text(
                '${backupPlural(preview.ocrPageCount, 'page', 'pages')} of recognised text',
              ),
            if (preview.vaultFileCount > 0)
              Text(
                backupPlural(
                  preview.vaultFileCount,
                  'vault file',
                  'vault files',
                ),
              ),
            if (preview.alreadyInLibrary > 0)
              BackupNote(
                Icons.info_outline_rounded,
                '${backupPlural(preview.alreadyInLibrary, 'document is', 'documents are')} already in your library and will be skipped.',
              ),
            if (vaultNote != null)
              BackupNote(
                Icons.lock_outline_rounded,
                vaultNote,
                warning: preview.vaultMode == VaultRestoreMode.differentVault,
              ),
            if (preview.hasSettings)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Also restore settings'),
                subtitle: const Text('Replaces theme and view settings.'),
                value: state.restoreSettings,
                onChanged: state.isBusy
                    ? null
                    : (value) => context.read<BackupBloc>().add(
                        RestoreSettingsToggled(value),
                      ),
              ),
            const SizedBox(height: AppSpacing.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: state.isBusy
                      ? null
                      : () => context.read<BackupBloc>().add(
                          const RestorePreviewDismissed(),
                        ),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilledButton(
                  onPressed: state.isBusy
                      ? null
                      : () => _confirmRestore(context),
                  child: const Text('Restore'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
