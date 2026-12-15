import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/byte_size_extension.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/extensions/date_format_extension.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/file_type_visuals.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/vault_models.dart';
import 'bloc/vault_gate_bloc.dart';
import 'bloc/vault_items_bloc.dart';
import 'widgets/vault_dialogs.dart';

/// The unlocked vault: its files, adding files and vault settings.
class VaultContentsView extends StatelessWidget {
  const VaultContentsView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<VaultItemsBloc, VaultItemsState>(
      listenWhen: (a, b) => a.message != b.message && b.message != null,
      listener: (context, state) {
        final message = state.message;
        if (message != null) {
          context.showMessage(message.text, isError: message.isError);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Vault'),
          actions: const [_LockButton(), _VaultMenu()],
        ),
        floatingActionButton: const _AddButton(),
        body: const Stack(children: [_ItemsBody(), _BusyOverlay()]),
      ),
    );
  }
}

class _LockButton extends StatelessWidget {
  const _LockButton();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Lock vault',
      icon: const Icon(Icons.lock_rounded),
      onPressed: () =>
          context.read<VaultGateBloc>().add(const VaultLockRequested()),
    );
  }
}

class _VaultMenu extends StatelessWidget {
  const _VaultMenu();

  Future<void> _changePin(BuildContext context) async {
    final gate = context.read<VaultGateBloc>();
    final result = await showChangePinDialog(context);
    if (result == null) return;
    gate.add(VaultPinChangeRequested(currentPin: result.$1, newPin: result.$2));
  }

  Future<void> _erase(BuildContext context) async {
    final gate = context.read<VaultGateBloc>();
    final confirmed = await showEraseVaultDialog(context);
    if (confirmed) gate.add(const VaultEraseRequested());
  }

  @override
  Widget build(BuildContext context) {
    final gate = context.watch<VaultGateBloc>().state;
    return PopupMenuButton<void>(
      tooltip: 'More options',
      enabled: !gate.busy,
      itemBuilder: (_) => [
        PopupMenuItem(
          onTap: () => _changePin(context),
          child: const ListTile(
            leading: Icon(Icons.pin_outlined),
            title: Text('Change PIN'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        if (gate.biometricsSupported)
          PopupMenuItem(
            onTap: () => context.read<VaultGateBloc>().add(
              VaultBiometricsToggled(!gate.biometricsEnabled),
            ),
            child: ListTile(
              leading: const Icon(Icons.fingerprint_rounded),
              title: const Text('Biometric unlock'),
              trailing: Icon(
                gate.biometricsEnabled
                    ? Icons.toggle_on_rounded
                    : Icons.toggle_off_outlined,
                color: gate.biometricsEnabled ? context.colors.primary : null,
                semanticLabel: gate.biometricsEnabled ? 'On' : 'Off',
              ),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        PopupMenuItem(
          onTap: () => _erase(context),
          child: const ListTile(
            leading: Icon(Icons.delete_forever_outlined),
            title: Text('Erase vault'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton();

  @override
  Widget build(BuildContext context) {
    final busy = context.select((VaultItemsBloc b) => b.state.isBusy);
    return FloatingActionButton.extended(
      onPressed: busy
          ? null
          : () => context.read<VaultItemsBloc>().add(
              const VaultAddFilesRequested(),
            ),
      icon: const Icon(Icons.add_rounded),
      label: const Text('Add files'),
    );
  }
}

class _ItemsBody extends StatelessWidget {
  const _ItemsBody();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<VaultItemsBloc>().state;
    return switch (state.status) {
      VaultItemsStatus.loading => const LoadingView(),
      VaultItemsStatus.failure => ErrorStateView(
        message: state.failure?.message ?? 'The vault could not be read.',
        onRetry: () =>
            context.read<VaultItemsBloc>().add(const VaultItemsStarted()),
      ),
      VaultItemsStatus.ready when state.items.isEmpty => EmptyStateView(
        icon: Icons.lock_outline_rounded,
        title: 'Your vault is empty',
        message:
            'Add files from your device, or choose "Move to vault" on a '
            'file in your library.',
        action: FilledButton.tonalIcon(
          onPressed: state.isBusy
              ? null
              : () => context.read<VaultItemsBloc>().add(
                  const VaultAddFilesRequested(),
                ),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add files'),
        ),
      ),
      VaultItemsStatus.ready => ListView.builder(
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: state.items.length,
        itemBuilder: (context, index) => _VaultItemTile(state.items[index]),
      ),
    };
  }
}

class _VaultItemTile extends StatelessWidget {
  const _VaultItemTile(this.item);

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

class _BusyOverlay extends StatelessWidget {
  const _BusyOverlay();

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
