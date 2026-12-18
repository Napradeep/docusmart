import 'package:flutter/material.dart';

import 'widgets/vault_item_preview.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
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
            VaultViewerStatus.ready => VaultItemPreview(state.opened!),
          },
        );
      },
    );
  }
}
