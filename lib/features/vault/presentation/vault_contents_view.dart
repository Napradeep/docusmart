import 'package:flutter/material.dart';

import 'widgets/vault_lock_button.dart';
import 'widgets/vault_menu.dart';
import 'widgets/vault_add_button.dart';
import 'widgets/vault_items_body.dart';
import 'widgets/vault_busy_overlay.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../shared/extensions/context_extensions.dart';
import 'bloc/vault_items_bloc.dart';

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
          actions: const [VaultLockButton(), VaultMenu()],
        ),
        floatingActionButton: const VaultAddButton(),
        body: const Stack(children: [VaultItemsBody(), VaultBusyOverlay()]),
      ),
    );
  }
}
