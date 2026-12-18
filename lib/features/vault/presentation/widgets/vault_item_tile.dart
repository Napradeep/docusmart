import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_routes.dart';
import '../../../../shared/extensions/byte_size_extension.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/extensions/date_format_extension.dart';
import '../../../../shared/widgets/dialogs.dart';
import '../../../../shared/widgets/file_type_visuals.dart';
import '../../domain/vault_models.dart';
import '../bloc/vault_items_bloc.dart';

class VaultItemTile extends StatelessWidget {
  const VaultItemTile(this.item, {super.key});

  final VaultItem item;

  Rect? _origin(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _run(BuildContext context, VaultItemAction action) {
    final bloc = context.read<VaultItemsBloc>();
    switch (action) {
      case VaultItemAction.share:
        bloc.add(VaultItemShareRequested(item.id, origin: _origin(context)));
      case VaultItemAction.moveToLibrary:
        _confirmMoveToLibrary(context, bloc);
      case VaultItemAction.delete:
        _confirmDelete(context, bloc);
    }
  }

  Future<void> _confirmMoveToLibrary(
    BuildContext context,
    VaultItemsBloc bloc,
  ) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Move to library?',
      message:
          '"${item.name}" is decrypted and saved in your library, where it '
          'appears in lists and search again.',
      confirmLabel: 'Move',
    );
    if (confirmed) bloc.add(VaultItemMoveToLibraryRequested(item.id));
  }

  Future<void> _confirmDelete(BuildContext context, VaultItemsBloc bloc) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete from vault?',
      message: '"${item.name}" is deleted permanently. This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed) bloc.add(VaultItemDeleteRequested(item.id));
  }

  Future<void> _open(BuildContext context) async {
    final action = await context.push<VaultItemAction>(
      AppRoutes.vaultItem(item.id),
    );
    if (action != null && context.mounted) _run(context, action);
  }

  Future<void> _showMenu(BuildContext context) async {
    final action = await showModalBottomSheet<VaultItemAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.titleMedium,
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('Share'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(VaultItemAction.share),
            ),
            ListTile(
              leading: const Icon(Icons.lock_open_rounded),
              title: const Text('Move to library'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(VaultItemAction.moveToLibrary),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: context.colors.error,
              ),
              title: Text(
                'Delete',
                style: TextStyle(color: context.colors.error),
              ),
              onTap: () =>
                  Navigator.of(sheetContext).pop(VaultItemAction.delete),
            ),
          ],
        ),
      ),
    );
    if (action != null && context.mounted) _run(context, action);
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.select((VaultItemsBloc b) => b.state.isBusy);
    final type = item.fileType;
    final color = type.colorFor(context.theme.brightness);
    return ListTile(
      enabled: !busy,
      // Type icons only: vault files never get thumbnails.
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.14),
        foregroundColor: color,
        child: Icon(type.icon),
      ),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${type.label} · ${item.sizeBytes.toReadableSize()} · '
        '${item.addedAt.formatDate(context)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _open(context),
      trailing: IconButton(
        tooltip: 'More options',
        icon: const Icon(Icons.more_vert_rounded),
        onPressed: busy ? null : () => _showMenu(context),
      ),
    );
  }
}
