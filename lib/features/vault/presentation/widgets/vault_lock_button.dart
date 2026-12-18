import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/vault_gate_bloc.dart';

class VaultLockButton extends StatelessWidget {
  const VaultLockButton({super.key});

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
