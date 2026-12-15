import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../domain/vault_models.dart';
import 'pin_field.dart';

/// Asks for the current and a new PIN. Returns (current, new) or null.
Future<(String, String)?> showChangePinDialog(BuildContext context) =>
    showDialog<(String, String)>(
      context: context,
      builder: (_) => const _ChangePinDialog(),
    );

/// Asks for the recovery key and a new PIN. Returns (key, pin) or null.
Future<(String, String)?> showRecoveryDialog(BuildContext context) =>
    showDialog<(String, String)>(
      context: context,
      builder: (_) => const _RecoveryDialog(),
    );

/// Strong confirmation before erasing the vault: the user must type ERASE.
Future<bool> showEraseVaultDialog(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => const _EraseDialog(),
    ) ??
    false;

String? _confirmMatches(String? value, TextEditingController first) =>
    value == first.text ? null : 'The PINs do not match.';

class _ChangePinDialog extends StatefulWidget {
  const _ChangePinDialog();

  @override
  State<_ChangePinDialog> createState() => _ChangePinDialogState();
}

class _ChangePinDialogState extends State<_ChangePinDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop((_current.text, _pin.text));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change PIN'),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PinField(
              controller: _current,
              label: 'Current PIN',
              autofocus: true,
              textInputAction: TextInputAction.next,
              validator: (v) =>
                  (v ?? '').isEmpty ? 'Enter your current PIN.' : null,
            ),
            const SizedBox(height: AppSpacing.md),
            PinField(
              controller: _pin,
              label: 'New PIN',
              textInputAction: TextInputAction.next,
              validator: (v) => VaultPinRules.check(v ?? ''),
            ),
            const SizedBox(height: AppSpacing.md),
            PinField(
              controller: _confirm,
              label: 'Confirm new PIN',
              textInputAction: TextInputAction.done,
              validator: (v) => _confirmMatches(v, _pin),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Change PIN')),
      ],
    );
  }
}

class _RecoveryDialog extends StatefulWidget {
  const _RecoveryDialog();

  @override
  State<_RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends State<_RecoveryDialog> {
  final _form = GlobalKey<FormState>();
  final _key = TextEditingController();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _key.dispose();
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop((_key.text.trim(), _pin.text));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Unlock with recovery key'),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the recovery key you saved when you set up the vault, '
              'then choose a new PIN.',
              style: context.textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            TextFormField(
              controller: _key,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Recovery key',
                hintText: 'XXXX-XXXX-XXXX-XXXX-…',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.key_outlined),
              ),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Enter your recovery key.' : null,
            ),
            const SizedBox(height: AppSpacing.md),
            PinField(
              controller: _pin,
              label: 'New PIN',
              textInputAction: TextInputAction.next,
              validator: (v) => VaultPinRules.check(v ?? ''),
            ),
            const SizedBox(height: AppSpacing.md),
            PinField(
              controller: _confirm,
              label: 'Confirm new PIN',
              textInputAction: TextInputAction.done,
              validator: (v) => _confirmMatches(v, _pin),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Unlock')),
      ],
    );
  }
}

class _EraseDialog extends StatefulWidget {
  const _EraseDialog();

  @override
  State<_EraseDialog> createState() => _EraseDialogState();
}

class _EraseDialogState extends State<_EraseDialog> {
  static const String _word = 'ERASE';
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: colors.error),
      title: const Text('Erase the vault?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Every file in the vault is deleted permanently, along with your '
            'PIN and recovery key. This cannot be undone.',
          ),
          const SizedBox(height: AppSpacing.lg),
          const Text('Type $_word to confirm.'),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _controller,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
          ),
          onPressed: _controller.text.trim().toUpperCase() == _word
              ? () => Navigator.of(context).pop(true)
              : null,
          child: const Text('Erase vault'),
        ),
      ],
    );
  }
}
