import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../shared/extensions/byte_size_extension.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/extensions/date_format_extension.dart';
import '../../../../shared/models/document_enums.dart';
import '../bloc/backup_bloc.dart';

/// Renders the backup and restore history for the current library.
class BackupHistory extends StatelessWidget {
  const BackupHistory({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<BackupBloc>().state;
    return switch (state.historyStatus) {
      HistoryStatus.loading => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      HistoryStatus.failure => Row(
        children: [
          const Expanded(child: Text('History could not be loaded.')),
          TextButton(
            onPressed: () =>
                context.read<BackupBloc>().add(const BackupStarted()),
            child: const Text('Retry'),
          ),
        ],
      ),
      HistoryStatus.ready when state.history.isEmpty => Text(
        'No backups yet.',
        style: context.textTheme.bodyMedium?.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
      HistoryStatus.ready => Column(
        children: [
          for (final history in state.history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                switch (history.status) {
                  BackupStatus.success =>
                    history.kind == BackupKind.backup
                        ? Icons.backup_outlined
                        : Icons.restore_rounded,
                  BackupStatus.cancelled => Icons.block_rounded,
                  BackupStatus.failed => Icons.error_outline_rounded,
                },
                color: history.status == BackupStatus.failed
                    ? context.colors.error
                    : null,
              ),
              title: Text(switch ((history.kind, history.status)) {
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
                  history.createdAt.formatDateTime(context),
                  if (history.documentCount != null)
                    '${history.documentCount} '
                        '${history.documentCount == 1 ? 'document' : 'documents'}',
                  if (history.sizeBytes != null)
                    history.sizeBytes!.toReadableSize(),
                ].join(' · '),
              ),
            ),
        ],
      ),
    };
  }
}
