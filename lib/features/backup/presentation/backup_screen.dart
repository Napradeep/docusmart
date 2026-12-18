import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../settings/presentation/bloc/settings_bloc.dart';
import '../domain/backup_models.dart';
import 'bloc/backup_bloc.dart';
import 'widgets/backup_actions.dart';
import 'widgets/backup_history.dart';
import 'widgets/backup_progress_overlay.dart';

/// Backup and restore entry point. Expects a [BackupBloc] above it.
class BackupScreen extends StatelessWidget {
  const BackupScreen({super.key});

  Future<void> _handleNotice(BuildContext context, BackupNotice notice) async {
    switch (notice) {
      case BackupMessage(:final text, :final isError):
        context.showMessage(text, isError: isError);
      case RestoreFinished(:final result):
        if (result.settingsRestored) {
          context.read<SettingsBloc>().add(const SettingsStarted());
        }
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            icon: const Icon(Icons.check_circle_outline_rounded),
            title: const Text('Restore finished'),
            content: Text(_restoreSummary(result)),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
    }
  }

  String _restoreSummary(RestoreResult result) => [
    '${backupPlural(result.documentsRestored, 'document', 'documents')} restored.',
    if (result.documentsSkipped > 0)
      '${backupPlural(result.documentsSkipped, 'document was', 'documents were')} '
          'already in your library and skipped.',
    if (result.foldersCreated > 0)
      '${backupPlural(result.foldersCreated, 'folder', 'folders')} created.',
    if (result.vaultFilesRestored > 0)
      '${backupPlural(result.vaultFilesRestored, 'vault file', 'vault files')} '
          'restored. Open them with the vault PIN from the backup.',
    if (result.vaultSkipped > 0)
      '${backupPlural(result.vaultSkipped, 'vault file was', 'vault files were')} '
          'not restored because this device has a different vault.',
    if (result.settingsRestored) 'Settings restored.',
  ].join('\n');

  Future<void> _confirmStop(BuildContext context) async {
    final bloc = context.read<BackupBloc>();
    if (!bloc.state.canCancel) return;
    final shouldStop = await showConfirmDialog(
      context,
      title: 'Stop?',
      message: 'Nothing is saved or restored if you stop now.',
      confirmLabel: 'Stop',
      destructive: true,
    );
    if (shouldStop) bloc.add(const BackupCancelRequested());
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BackupBloc, BackupState>(
      listenWhen: (previous, current) =>
          previous.notice != current.notice && current.notice != null,
      listener: (context, state) => _handleNotice(context, state.notice!),
      builder: (context, state) => PopScope(
        canPop: !state.isBusy,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmStop(context);
        },
        child: Scaffold(
          appBar: AppBar(title: const Text('Backup & restore')),
          body: Stack(
            children: [
              ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  const BackupCreateCard(),
                  const SizedBox(height: AppSpacing.md),
                  if (state.preview case final preview?)
                    BackupPreviewCard(preview: preview)
                  else
                    const BackupRestoreCard(),
                  const SizedBox(height: AppSpacing.xl),
                  Text('History', style: context.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  const BackupHistory(),
                ],
              ),
              if (state.progress case final progress?)
                BackupProgressOverlay(
                  progress: progress,
                  onCancel: state.canCancel
                      ? () => _confirmStop(context)
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
