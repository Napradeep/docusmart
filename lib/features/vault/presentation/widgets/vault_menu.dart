import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../shared/extensions/context_extensions.dart';
import '../bloc/vault_gate_bloc.dart';
import 'vault_dialogs.dart';

class VaultMenu extends StatelessWidget {
  const VaultMenu({super.key});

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
