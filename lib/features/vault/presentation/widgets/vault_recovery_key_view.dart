import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../bloc/vault_gate_bloc.dart';

class VaultRecoveryKeyView extends StatefulWidget {
  const VaultRecoveryKeyView({super.key});

  @override
  State<VaultRecoveryKeyView> createState() => _RecoveryKeyViewState();
}

class _RecoveryKeyViewState extends State<VaultRecoveryKeyView> {
  bool _saved = false;

  @override
  Widget build(BuildContext context) {
    final key = context.select((VaultGateBloc b) => b.state.recoveryKey) ?? '';
    final colors = context.colors;
    // The key is shown only once: leaving before confirming is blocked.
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Your recovery key'),
          automaticallyImplyLeading: false,
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            children: [
              Text(
                'If you forget your PIN, this key is the only way to open '
                'the vault. Write it down or store it in a password manager. '
                'It will not be shown again.',
                style: context.textTheme.bodyLarge,
              ),
              const SizedBox(height: AppSpacing.xl),
              Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: SelectableText(
                    key,
                    key: const ValueKey('recoveryKey'),
                    textAlign: TextAlign.center,
                    style: context.textTheme.titleLarge?.copyWith(
                      fontFamily: 'monospace',
                      fontFeatures: const [FontFeature.tabularFigures()],
                      letterSpacing: 1.5,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Align(
                child: TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: key));
                    if (context.mounted) {
                      context.showMessage('Recovery key copied.');
                    }
                  },
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Copy'),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Card(
                color: colors.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: colors.onErrorContainer,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Text(
                          'If you lose both your PIN and this recovery key, '
                          'your vault files are gone for good. Nobody, '
                          'including us, can recover them.',
                          style: context.textTheme.bodyMedium?.copyWith(
                            color: colors.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              CheckboxListTile(
                value: _saved,
                onChanged: (v) => setState(() => _saved = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('I have saved my recovery key'),
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                onPressed: _saved
                    ? () => context.read<VaultGateBloc>().add(
                        const VaultRecoveryKeySaved(),
                      )
                    : null,
                child: const Text('Continue'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
