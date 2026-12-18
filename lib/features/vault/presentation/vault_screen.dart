import 'package:flutter/material.dart';

import 'widgets/vault_setup_view.dart';
import 'widgets/vault_recovery_key_view.dart';
import 'widgets/vault_lock_view.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/vault_models.dart';
import 'bloc/vault_gate_bloc.dart';
import 'bloc/vault_items_bloc.dart';
import 'vault_contents_view.dart';

/// The vault: setup, the one-time recovery key, the lock screen and, once
/// unlocked, the vault's files.
///
/// Leaving this screen locks the vault.
class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key, required this.itemsBloc, this.moveRequest});

  /// Creates the file list's BLoC each time the vault is unlocked.
  final VaultItemsBloc Function() itemsBloc;

  /// Library documents to move in after unlocking.
  final VaultMoveRequest? moveRequest;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  late final VaultGateBloc _gate;
  Set<int>? _pendingMove;

  @override
  void initState() {
    super.initState();
    _gate = context.read<VaultGateBloc>();
    final ids = widget.moveRequest?.documentIds;
    if (ids != null && ids.isNotEmpty) _pendingMove = ids;
  }

  @override
  void dispose() {
    if (!_gate.isClosed) _gate.add(const VaultLockRequested());
    super.dispose();
  }

  VaultItemsBloc _createItemsBloc() {
    final bloc = widget.itemsBloc()..add(const VaultItemsStarted());
    final pending = _pendingMove;
    if (pending != null) {
      _pendingMove = null;
      bloc.add(VaultMoveFromLibraryRequested(pending));
    }
    return bloc;
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<VaultGateBloc, VaultGateState>(
      listenWhen: (a, b) => a.message != b.message && b.message != null,
      listener: (context, state) {
        final message = state.message;
        if (message != null) {
          context.showMessage(message.text, isError: message.isError);
        }
      },
      buildWhen: (a, b) => a.status != b.status,
      builder: (context, state) => switch (state.status) {
        VaultGateStatus.loading => Scaffold(
          appBar: AppBar(title: const Text('Vault')),
          body: const LoadingView(),
        ),
        VaultGateStatus.failure => Scaffold(
          appBar: AppBar(title: const Text('Vault')),
          body: ErrorStateView(
            message: state.failure?.message ?? 'The vault could not be opened.',
            onRetry: () => _gate.add(const VaultGateStarted()),
          ),
        ),
        VaultGateStatus.notSetUp => VaultSetupView(
          hasPendingMove: _pendingMove != null,
        ),
        VaultGateStatus.showRecoveryKey => const VaultRecoveryKeyView(),
        VaultGateStatus.locked => const VaultLockView(),
        VaultGateStatus.unlocked => BlocProvider(
          create: (_) => _createItemsBloc(),
          child: const VaultContentsView(),
        ),
      },
    );
  }
}
