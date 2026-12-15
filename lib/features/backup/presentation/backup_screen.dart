import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/byte_size_extension.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/extensions/date_format_extension.dart';
import '../../../shared/models/document_enums.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../settings/presentation/bloc/settings_bloc.dart';
import '../domain/backup_models.dart';
import 'bloc/backup_bloc.dart';

/// Backup and restore. Expects a [BackupBloc] above it.
class BackupScreen extends StatelessWidget {
  const BackupScreen({super.key});

  Future<void> _onNotice(BuildContext context, BackupNotice notice) async {
    switch (notice) {
      case BackupMessage(:final text, :final isError):
        context.showMessage(text, isError: isError);
      case RestoreFinished(:final result):
        if (result.settingsRestored) {
          context.read<SettingsBloc>().add(const SettingsStarted());
        }
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            icon: const Icon(Icons.check_circle_outline_rounded),
            title: const Text('Restore finished'),
            content: Text(_restoreSummary(result)),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
    }
  }

  static String _plural(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  static String _restoreSummary(RestoreResult r) {
    final lines = <String>[
      '${_plural(r.documentsRestored, 'document', 'documents')} restored.',
      if (r.documentsSkipped > 0)
        '${_plural(r.documentsSkipped, 'document was', 'documents were')} '
            'already in your library and skipped.',
      if (r.foldersCreated > 0)
        '${_plural(r.foldersCreated, 'folder', 'folders')} created.',
      if (r.vaultFilesRestored > 0)
        '${_plural(r.vaultFilesRestored, 'vault file', 'vault files')} '
            'restored. Open them with the vault PIN from the backup.',
      if (r.vaultSkipped > 0)
        '${_plural(r.vaultSkipped, 'vault file was', 'vault files were')} '
            'not restored because this device has a different vault.',
      if (r.settingsRestored) 'Settings restored.',
    ];
    return lines.join('\n');
  }

  Future<void> _confirmStop(BuildContext context) async {
    final bloc = context.read<BackupBloc>();
    if (!bloc.state.canCancel) return;
    final stop = await showConfirmDialog(
      context,
      title: 'Stop?',
      message: 'Nothing is saved or restored if you stop now.',
      confirmLabel: 'Stop',
      destructive: true,
    );
    if (stop) bloc.add(const BackupCancelRequested());
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BackupBloc, BackupState>(
      listenWhen: (a, b) => a.notice != b.notice && b.notice != null,
      listener: (context, state) => _onNotice(context, state.notice!),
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
                  const _BackupCard(),
                  const SizedBox(height: AppSpacing.md),
                  if (state.preview case final preview?)
                    _PreviewCard(preview)
                  else
                    const _RestoreCard(),
                  const SizedBox(height: AppSpacing.xl),
                  Text('History', style: context.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  const _History(),
                ],
              ),
              if (state.progress case final progress?)
                _ProgressOverlay(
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

class _Note extends StatelessWidget {
  const _Note(this.icon, this.text, {this.warning = false});

  final IconData icon;
  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final color = warning
        ? context.colors.error
        : context.colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: context.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackupCard extends StatelessWidget {
  const _BackupCard();

  @override
  Widget build(BuildContext context) {
    final busy = context.select((BackupBloc b) => b.state.isBusy);
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Back up', style: context.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Saves your documents, folders, stars, recognised text, vault '
              'and settings in one ZIP file. You choose where to save it.',
            ),
            const _Note(
              Icons.info_outline_rounded,
              'Items in the recycle bin are not included.',
            ),
            const _Note(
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

class _RestoreCard extends StatelessWidget {
  const _RestoreCard();

  @override
  Widget build(BuildContext context) {
    final busy = context.select((BackupBloc b) => b.state.isBusy);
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

class _PreviewCard extends StatelessWidget {
  const _PreviewCard(this.preview);

  final BackupPreview preview;

  static String _plural(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  Future<void> _confirm(BuildContext context) async {
    final bloc = context.read<BackupBloc>();
    final ok = await showConfirmDialog(
      context,
      title: 'Restore this backup?',
      message:
          'Documents and folders from the backup are added to your library. '
          'Nothing already on this device is replaced.',
      confirmLabel: 'Restore',
    );
    if (ok) bloc.add(const RestoreConfirmed());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<BackupBloc>().state;
    final p = preview;
    final vaultNote = switch (p.vaultMode) {
      VaultRestoreMode.none => null,
      VaultRestoreMode.restoreVault =>
        'The vault is restored as it was. Open it with the PIN or recovery '
            'key it had when the backup was made.',
      VaultRestoreMode.addToVault =>
        'Vault files missing on this device are added to your vault.',
      VaultRestoreMode.differentVault =>
        'This device has a different vault, so vault files are not '
            'restored. To restore them, erase this vault first.',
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
              p.fileName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.bodyMedium,
            ),
            Text(
              'Made ${p.createdAt.formatDateTime(context)} · '
              '${p.totalBytes.toReadableSize()}',
              style: context.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(_plural(p.documentCount, 'document', 'documents')),
            Text(_plural(p.folderCount, 'folder', 'folders')),
            if (p.ocrPageCount > 0)
              Text(
                '${_plural(p.ocrPageCount, 'page', 'pages')} of recognised '
                'text',
              ),
            if (p.vaultFileCount > 0)
              Text(_plural(p.vaultFileCount, 'vault file', 'vault files')),
            if (p.alreadyInLibrary > 0)
              _Note(
                Icons.info_outline_rounded,
                '${_plural(p.alreadyInLibrary, 'document is', 'documents are')}'
                ' already in your library and will be skipped.',
              ),
            if (vaultNote != null)
              _Note(
                Icons.lock_outline_rounded,
                vaultNote,
                warning: p.vaultMode == VaultRestoreMode.differentVault,
              ),
            if (p.hasSettings)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Also restore settings'),
                subtitle: const Text('Replaces theme and view settings.'),
                value: state.restoreSettings,
                onChanged: state.isBusy
                    ? null
                    : (v) => context.read<BackupBloc>().add(
                        RestoreSettingsToggled(v),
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
                  onPressed: state.isBusy ? null : () => _confirm(context),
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

class _History extends StatelessWidget {
  const _History();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<BackupBloc>().state;
    switch (state.historyStatus) {
      case HistoryStatus.loading:
        return const Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Center(child: CircularProgressIndicator()),
        );
      case HistoryStatus.failure:
        return Row(
          children: [
            const Expanded(child: Text('History could not be loaded.')),
            TextButton(
              onPressed: () =>
                  context.read<BackupBloc>().add(const BackupStarted()),
              child: const Text('Retry'),
            ),
          ],
        );
      case HistoryStatus.ready when state.history.isEmpty:
        return Text(
          'No backups yet.',
          style: context.textTheme.bodyMedium?.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        );
      case HistoryStatus.ready:
        return Column(
          children: [
            for (final h in state.history)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  switch (h.status) {
                    BackupStatus.success =>
                      h.kind == BackupKind.backup
                          ? Icons.backup_outlined
                          : Icons.restore_rounded,
                    BackupStatus.cancelled => Icons.block_rounded,
                    BackupStatus.failed => Icons.error_outline_rounded,
                  },
                  color: h.status == BackupStatus.failed
                      ? context.colors.error
                      : null,
                ),
                title: Text(switch ((h.kind, h.status)) {
                  (BackupKind.backup, BackupStatus.success) => 'Backup saved',
                  (BackupKind.backup, BackupStatus.cancelled) =>
                    'Backup not saved',
                  (BackupKind.backup, BackupStatus.failed) => 'Backup failed',
                  (BackupKind.restore, BackupStatus.success) => 'Restored',
                  (BackupKind.restore, BackupStatus.cancelled) =>
                    'Restore stopped',
                  (BackupKind.restore, BackupStatus.failed) => 'Restore failed',
                }),
                subtitle: Text(
                  [
                    h.createdAt.formatDateTime(context),
                    if (h.documentCount != null)
                      '${h.documentCount} '
                          '${h.documentCount == 1 ? 'document' : 'documents'}',
                    if (h.sizeBytes != null) h.sizeBytes!.toReadableSize(),
                  ].join(' · '),
                ),
              ),
          ],
        );
    }
  }
}

class _ProgressOverlay extends StatelessWidget {
  const _ProgressOverlay({required this.progress, required this.onCancel});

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
