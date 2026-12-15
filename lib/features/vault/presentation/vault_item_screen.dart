import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/models/document_enums.dart';
import '../../../shared/widgets/file_type_visuals.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/vault_models.dart';
import 'bloc/vault_viewer_bloc.dart';

/// Shows a decrypted vault file from memory. Nothing is written to disk.
///
/// Closes when the vault locks. Share, move and delete are returned to the
/// vault list as a [VaultItemAction], which runs them with confirmation.
class VaultItemScreen extends StatelessWidget {
  const VaultItemScreen({super.key});

  void _close(BuildContext context, [VaultItemAction? action]) {
    if (context.canPop()) {
      context.pop(action);
    } else {
      context.go(AppRoutes.vault);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<VaultViewerBloc, VaultViewerState>(
      listenWhen: (a, b) =>
          a.status != b.status && b.status == VaultViewerStatus.locked,
      listener: (context, state) => _close(context),
      builder: (context, state) {
        final item = state.opened?.item;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              item?.name ?? 'Vault file',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (item != null) ...[
                IconButton(
                  tooltip: 'Share',
                  icon: const Icon(Icons.share_outlined),
                  onPressed: () => _close(context, VaultItemAction.share),
                ),
                PopupMenuButton<VaultItemAction>(
                  tooltip: 'More options',
                  onSelected: (action) => _close(context, action),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: VaultItemAction.moveToLibrary,
                      child: ListTile(
                        leading: Icon(Icons.lock_open_rounded),
                        title: Text('Move to library'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: VaultItemAction.delete,
                      child: ListTile(
                        leading: Icon(Icons.delete_outline_rounded),
                        title: Text('Delete'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          body: switch (state.status) {
            VaultViewerStatus.loading => const LoadingView(
              label: 'Decrypting…',
            ),
            VaultViewerStatus.locked => const SizedBox.shrink(),
            VaultViewerStatus.failure => ErrorStateView(
              message:
                  state.failure?.message ?? 'The file could not be opened.',
              onRetry: () => context.read<VaultViewerBloc>().add(
                const VaultViewerStarted(),
              ),
            ),
            VaultViewerStatus.ready => _Preview(state.opened!),
          },
        );
      },
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview(this.opened);

  final OpenedVaultItem opened;

  @override
  Widget build(BuildContext context) {
    final item = opened.item;
    return switch (item.fileType) {
      DocumentFileType.pdf => PdfViewer.data(
        opened.bytes,
        // Unique per item so pdfrx never mixes up two vault files.
        sourceName: 'vault-item-${item.id}',
        params: PdfViewerParams(
          backgroundColor: context.colors.surfaceContainerHighest,
          loadingBannerBuilder: (context, downloaded, total) =>
              const LoadingView(label: 'Opening PDF…'),
          errorBannerBuilder: (context, error, stackTrace, ref) => _NoPreview(
            item: item,
            message: error is PdfPasswordException
                ? 'This PDF is password protected. Share it to open it '
                      'in another app.'
                : 'This PDF could not be shown. It may be damaged.',
          ),
        ),
      ),
      DocumentFileType.image => _ImagePreview(opened),
      DocumentFileType.text => _TextPreview(opened),
      _ => _NoPreview(
        item: item,
        message:
            'DocuSmart cannot show ${item.fileType.label} files. Share it to '
            'open it in another app.',
      ),
    };
  }
}

class _ImagePreview extends StatefulWidget {
  const _ImagePreview(this.opened);

  final OpenedVaultItem opened;

  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  late final MemoryImage _image = MemoryImage(widget.opened.bytes);

  @override
  void dispose() {
    // Do not leave the decoded picture in the app's image cache.
    unawaited(_image.evict());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.colors.surfaceContainerHighest,
      child: InteractiveViewer(
        maxScale: 8,
        child: Center(
          child: Image(
            image: _image,
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) => _NoPreview(
              item: widget.opened.item,
              message: 'This image could not be shown. It may be damaged.',
            ),
          ),
        ),
      ),
    );
  }
}

class _TextPreview extends StatefulWidget {
  const _TextPreview(this.opened);

  final OpenedVaultItem opened;

  @override
  State<_TextPreview> createState() => _TextPreviewState();
}

class _TextPreviewState extends State<_TextPreview> {
  /// Very large text is cut so the screen stays responsive.
  static const int _maxBytes = 2 * 1024 * 1024;

  late final String _text;
  late final bool _truncated;

  @override
  void initState() {
    super.initState();
    final bytes = widget.opened.bytes;
    _truncated = bytes.length > _maxBytes;
    _text = utf8.decode(
      _truncated ? bytes.sublist(0, _maxBytes) : bytes,
      allowMalformed: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_truncated)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Text(
                'Showing the first 2 MB. Share the file to see all of it.',
                style: context.textTheme.bodySmall,
              ),
            ),
          SelectableText(_text, style: context.textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _NoPreview extends StatelessWidget {
  const _NoPreview({required this.item, required this.message});

  final VaultItem item;
  final String message;

  @override
  Widget build(BuildContext context) {
    return EmptyStateView(
      icon: item.fileType.icon,
      title: 'No preview',
      message: message,
      action: FilledButton.tonalIcon(
        onPressed: () => context.canPop()
            ? context.pop(VaultItemAction.share)
            : context.go(AppRoutes.vault),
        icon: const Icon(Icons.share_outlined),
        label: const Text('Share'),
      ),
    );
  }
}
