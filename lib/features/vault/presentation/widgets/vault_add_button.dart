import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/vault_items_bloc.dart';

class VaultAddButton extends StatelessWidget {
  const VaultAddButton({super.key});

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
