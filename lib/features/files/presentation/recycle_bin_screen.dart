import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/extensions/date_format_extension.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/library_tiles.dart';
import '../../../shared/widgets/state_views.dart';
import 'bloc/file_operations_bloc.dart';
import 'bloc/recycle_bin_bloc.dart';

class RecycleBinScreen extends StatelessWidget {
  const RecycleBinScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<RecycleBinBloc>().state;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recycle bin'),
        actions: [
          if (!state.contents.isEmpty)
            TextButton(
              onPressed: () => _confirmEmpty(context),
              child: const Text('Empty'),
            ),
        ],
      ),
      body: switch (state.status) {
        RecycleBinStatus.initial ||
        RecycleBinStatus.loading => const LoadingView(),
        RecycleBinStatus.failure => ErrorStateView(
          message:
              state.failure?.message ?? 'The recycle bin could not be loaded.',
          onRetry: () =>
              context.read<RecycleBinBloc>().add(const RecycleBinStarted()),
        ),
        RecycleBinStatus.success when state.contents.isEmpty =>
          const EmptyStateView(
            icon: Icons.delete_outline_rounded,
            title: 'The recycle bin is empty',
            message:
                'Deleted files and folders stay here until you remove them.',
          ),
        RecycleBinStatus.success => _BinList(state: state),
      },
    );
  }

  static Future<void> _confirmEmpty(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Empty recycle bin?',
      message:
          'Everything in the recycle bin will be deleted permanently. '
          'This cannot be undone.',
      confirmLabel: 'Delete all',
      destructive: true,
    );
    if (confirmed && context.mounted) {
      context.read<FileOperationsBloc>().add(const RecycleBinEmptyRequested());
    }
  }
}

class _BinList extends StatelessWidget {
  const _BinList({required this.state});

  final RecycleBinState state;

  @override
  Widget build(BuildContext context) {
    final folders = state.contents.folders;
    final docs = state.contents.documents;
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            'Tap an item to restore it or delete it permanently.',
            style: context.textTheme.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
        for (final folder in folders)
          FolderListTile(
            folder: folder,
            subtitle: _deletedLabel(context, folder.deletedAt),
            onTap: () => _showItemMenu(
              context,
              folderIds: {folder.id},
              title: folder.name,
            ),
          ),
        for (final doc in docs)
          DocumentListTile(
            document: doc,
            subtitle: _deletedLabel(context, doc.deletedAt),
            onTap: () =>
                _showItemMenu(context, documentIds: {doc.id}, title: doc.name),
          ),
      ],
    );
  }

  static String _deletedLabel(BuildContext context, DateTime? at) =>
      at == null ? 'Deleted' : 'Deleted ${at.formatDate(context)}';

  static Future<void> _showItemMenu(
    BuildContext context, {
    required String title,
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
  }) {
    final ops = context.read<FileOperationsBloc>();
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: folderIds.isEmpty
                  ? null
                  : const Text('Includes everything that was inside it'),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.restore_rounded),
              title: const Text('Restore'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                ops.add(
                  ItemsRestoreRequested(
                    documentIds: documentIds,
                    folderIds: folderIds,
                  ),
                );
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete_forever_outlined,
                color: context.colors.error,
              ),
              title: Text(
                'Delete permanently',
                style: TextStyle(color: context.colors.error),
              ),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                final confirmed = await showConfirmDialog(
                  context,
                  title: 'Delete permanently?',
                  message:
                      '"$title" will be deleted from this device. '
                      'This cannot be undone.',
                  confirmLabel: 'Delete',
                  destructive: true,
                );
                if (confirmed) {
                  ops.add(
                    ItemsDeleteForeverRequested(
                      documentIds: documentIds,
                      folderIds: folderIds,
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
