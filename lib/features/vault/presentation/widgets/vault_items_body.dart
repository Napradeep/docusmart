import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../shared/widgets/state_views.dart';
import '../bloc/vault_items_bloc.dart';
import 'vault_item_tile.dart';

class VaultItemsBody extends StatelessWidget {
  const VaultItemsBody({super.key});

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
        itemBuilder: (context, index) => VaultItemTile(state.items[index]),
      ),
    };
  }
}
