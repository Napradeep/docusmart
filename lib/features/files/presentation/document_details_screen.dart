import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../ocr/domain/ocr_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/byte_size_extension.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/extensions/date_format_extension.dart';
import '../../../shared/models/document_enums.dart';
import '../../../shared/widgets/file_type_visuals.dart';
import '../../../shared/widgets/library_tiles.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/file_models.dart';
import 'bloc/document_details_bloc.dart';
import 'bloc/file_operations_bloc.dart';
import 'widgets/library_actions.dart';

class DocumentDetailsScreen extends StatelessWidget {
  const DocumentDetailsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<DocumentDetailsBloc>().state;
    final details = state.details;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Details'),
        actions: [
          if (details != null && !details.document.isDeleted)
            IconButton(
              tooltip: details.document.isFavorite
                  ? 'Remove from starred'
                  : 'Add to starred',
              icon: Icon(
                details.document.isFavorite
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
              ),
              onPressed: () => LibraryActions.setFavorite(context, {
                details.document.id,
              }, favorite: !details.document.isFavorite),
            ),
        ],
      ),
      body: switch (state.status) {
        DocumentDetailsStatus.loading => const LoadingView(),
        DocumentDetailsStatus.failure => ErrorStateView(
          title: 'File not available',
          message: state.failure?.message ?? 'The file could not be loaded.',
          onRetry: () =>
              context.canPop() ? context.pop() : context.go(AppRoutes.files),
        ),
        DocumentDetailsStatus.success => _DetailsBody(details: details!),
      },
    );
  }
}

class _DetailsBody extends StatelessWidget {
  const _DetailsBody({required this.details});

  final DocumentDetails details;

  @override
  Widget build(BuildContext context) {
    final doc = details.document;
    final location = details.location.isEmpty
        ? 'Files'
        : 'Files › ${details.location.map((f) => f.name).join(' › ')}';
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Row(
          children: [
            FileTypeBadge(document: doc, size: 56),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: SelectableText(
                doc.name,
                style: context.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        if (doc.isDeleted) ...[
          const SizedBox(height: AppSpacing.lg),
          _Banner(
            icon: Icons.delete_outline_rounded,
            text: 'This file is in the recycle bin.',
            actionLabel: 'Restore',
            onAction: () => context.read<FileOperationsBloc>().add(
              ItemsRestoreRequested(documentIds: {doc.id}),
            ),
          ),
        ] else if (!details.fileExists) ...[
          const SizedBox(height: AppSpacing.lg),
          const _Banner(
            icon: Icons.warning_amber_rounded,
            text:
                'The stored file is missing from this device. '
                'You can move this entry to the recycle bin.',
          ),
        ],
        if (!doc.isDeleted) ...[
          const SizedBox(height: AppSpacing.lg),
          _ActionButtons(details: details),
        ],
        const SizedBox(height: AppSpacing.lg),
        Card(
          child: Column(
            children: [
              _InfoRow('Type', '${doc.fileType.label} (${doc.mimeType})'),
              _InfoRow('Size', doc.sizeBytes.toReadableSize()),
              if (!doc.isDeleted) _InfoRow('Location', location),
              _InfoRow('Added', doc.createdAt.formatDateTime(context)),
              _InfoRow('Modified', doc.updatedAt.formatDateTime(context)),
              _InfoRow(
                'Last opened',
                doc.lastAccessedAt?.formatDateTime(context) ?? 'Never',
              ),
              _InfoRow('Times opened', '${doc.openCount}'),
              _InfoRow('Source', _sourceLabel(doc.source)),
              _InfoRow('SHA-256', doc.checksum, selectable: true),
            ],
          ),
        ),
      ],
    );
  }

  static String _sourceLabel(DocumentSource source) => switch (source) {
    DocumentSource.imported => 'Imported',
    DocumentSource.scanned => 'Scanned',
    DocumentSource.converted => 'Converted',
    DocumentSource.exported => 'Exported',
    DocumentSource.restored => 'Restored from backup',
  };
}

class _ActionButtons extends StatelessWidget {
  const _ActionButtons({required this.details});

  final DocumentDetails details;

  @override
  Widget build(BuildContext context) {
    final doc = details.document;
    final hasFile = details.fileExists;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        if (hasFile && !doc.isDeleted)
          FilledButton.icon(
            onPressed: () => context.push(AppRoutes.viewer(doc.id)),
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('Open'),
          ),
        if (hasFile)
          OutlinedButton.icon(
            onPressed: () => LibraryActions.openExternally(context, doc),
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('Open with'),
          ),
        if (hasFile && !doc.isDeleted && doc.supportsOcr)
          OutlinedButton.icon(
            onPressed: () => context.push(AppRoutes.ocrDocument(doc.id)),
            icon: const Icon(Icons.text_snippet_outlined),
            label: const Text('Recognise text'),
          ),
        if (hasFile)
          Builder(
            builder: (buttonContext) => OutlinedButton.icon(
              onPressed: () => LibraryActions.share(buttonContext, {doc.id}),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share'),
            ),
          ),
        OutlinedButton.icon(
          onPressed: () => LibraryActions.renameDocument(context, doc),
          icon: const Icon(Icons.drive_file_rename_outline_rounded),
          label: const Text('Rename'),
        ),
        OutlinedButton.icon(
          onPressed: () => LibraryActions.move(
            context,
            documentIds: {doc.id},
            currentFolderId: doc.folderId,
          ),
          icon: const Icon(Icons.drive_file_move_outlined),
          label: const Text('Move'),
        ),
        if (hasFile)
          OutlinedButton.icon(
            onPressed: () => LibraryActions.copy(context, {
              doc.id,
            }, currentFolderId: doc.folderId),
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Copy'),
          ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: context.colors.error,
          ),
          onPressed: () async {
            final confirmed = await LibraryActions.recycle(
              context,
              documentIds: {doc.id},
            );
            if (confirmed && context.mounted && context.canPop()) context.pop();
          },
          icon: const Icon(Icons.delete_outline_rounded),
          label: const Text('Delete'),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: context.colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Icon(icon, color: context.colors.onErrorContainer),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: context.colors.onErrorContainer),
              ),
            ),
            if (actionLabel != null)
              TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value, {this.selectable = false});

  final String label;
  final String value;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(
        label,
        style: context.textTheme.labelMedium?.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
      subtitle: selectable
          ? SelectableText(value, style: context.textTheme.bodyMedium)
          : Text(value, style: context.textTheme.bodyMedium),
      trailing: selectable
          ? IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy_rounded, size: 18),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Copied to clipboard.')),
                );
              },
            )
          : null,
    );
  }
}
