import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../domain/vault_models.dart';
import '../bloc/vault_gate_bloc.dart';
import 'pin_field.dart';

class VaultSetupView extends StatefulWidget {
  const VaultSetupView({super.key, required this.hasPendingMove});

  final bool hasPendingMove;

  @override
  State<VaultSetupView> createState() => _SetupViewState();
}

class _SetupViewState extends State<VaultSetupView> {
  final _form = GlobalKey<FormState>();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    context.read<VaultGateBloc>().add(VaultSetupRequested(_pin.text));
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.select((VaultGateBloc b) => b.state.busy);
    return Scaffold(
      appBar: AppBar(title: const Text('Set up vault')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            children: [
              Icon(
                Icons.shield_outlined,
                size: 56,
                color: context.colors.primary,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Keep private files locked',
                textAlign: TextAlign.center,
                style: context.textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Files in the vault are encrypted on this device and never '
                'appear in your library, search or recent files. Choose a '
                'PIN of ${VaultPinRules.minLength} to '
                '${VaultPinRules.maxLength} digits.',
                textAlign: TextAlign.center,
                style: context.textTheme.bodyMedium,
              ),
              if (widget.hasPendingMove) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Your selected files move in once the vault is ready.',
                  textAlign: TextAlign.center,
                  style: context.textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: AppSpacing.xl),
              PinField(
                controller: _pin,
                label: 'New PIN',
                enabled: !busy,
                autofocus: true,
                textInputAction: TextInputAction.next,
                validator: (v) => VaultPinRules.check(v ?? ''),
              ),
              const SizedBox(height: AppSpacing.md),
              PinField(
                controller: _confirm,
                label: 'Confirm PIN',
                enabled: !busy,
                textInputAction: TextInputAction.done,
                validator: (v) =>
                    v == _pin.text ? null : 'The PINs do not match.',
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton.icon(
                onPressed: busy ? null : _submit,
                icon: busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.lock_outline_rounded),
                label: Text(busy ? 'Creating vault…' : 'Create vault'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
