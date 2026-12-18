import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../bloc/vault_gate_bloc.dart';
import 'pin_field.dart';
import 'vault_dialogs.dart';

class VaultLockView extends StatefulWidget {
  const VaultLockView({super.key});

  @override
  State<VaultLockView> createState() => _LockViewState();
}

class _LockViewState extends State<VaultLockView> {
  final _pin = TextEditingController();
  final _pinFocus = FocusNode();
  Timer? _ticker;
  bool _wasBusy = false;

  @override
  void dispose() {
    _ticker?.cancel();
    _pin.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  /// The field is disabled while a PIN is checked, which drops focus and
  /// hides the keyboard. After a wrong PIN, focus it again for a retry.
  void _refocusAfterAttempt(VaultGateState state) {
    final finished = _wasBusy && !state.busy;
    _wasBusy = state.busy;
    if (!finished || state.status != VaultGateStatus.locked) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _waitLeft(_bloc.state.lockedUntil) == null) {
        _pinFocus.requestFocus();
      }
    });
  }

  VaultGateBloc get _bloc => context.read<VaultGateBloc>();

  /// Time left before another attempt is allowed, or null.
  Duration? _waitLeft(DateTime? lockedUntil) {
    if (lockedUntil == null) return null;
    final left = lockedUntil.difference(DateTime.now());
    return left > Duration.zero ? left : null;
  }

  void _syncTicker(DateTime? lockedUntil) {
    final waiting = _waitLeft(lockedUntil) != null;
    if (waiting && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (_waitLeft(_bloc.state.lockedUntil) == null) {
          _ticker?.cancel();
          _ticker = null;
        }
      });
    } else if (!waiting && _ticker != null) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _submit() {
    final pin = _pin.text;
    if (pin.isEmpty) return;
    _bloc.add(VaultPinSubmitted(pin));
    _pin.clear();
  }

  Future<void> _recover() async {
    final result = await showRecoveryDialog(context);
    if (result == null || !mounted) return;
    _bloc.add(
      VaultRecoverySubmitted(recoveryKey: result.$1, newPin: result.$2),
    );
  }

  Future<void> _erase() async {
    final confirmed = await showEraseVaultDialog(context);
    if (confirmed && mounted) _bloc.add(const VaultEraseRequested());
  }

  static String _format(Duration d) {
    final minutes = d.inMinutes;
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<VaultGateBloc>().state;
    _syncTicker(state.lockedUntil);
    _refocusAfterAttempt(state);
    final wait = _waitLeft(state.lockedUntil);
    final canTry = !state.busy && wait == null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vault'),
        actions: [
          PopupMenuButton<void>(
            tooltip: 'More options',
            itemBuilder: (_) => [
              PopupMenuItem(
                onTap: _erase,
                child: const ListTile(
                  leading: Icon(Icons.delete_forever_outlined),
                  title: Text('Lost both? Erase vault'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          children: [
            Icon(Icons.lock_rounded, size: 56, color: context.colors.primary),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Vault locked',
              textAlign: TextAlign.center,
              style: context.textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.xl),
            PinField(
              controller: _pin,
              focusNode: _pinFocus,
              label: 'PIN',
              enabled: canTry,
              autofocus: true,
              textInputAction: TextInputAction.done,
              errorText: wait != null ? null : state.pinError,
              onSubmitted: (_) => _submit(),
            ),
            if (wait != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Too many wrong attempts. Try again in ${_format(wait)}.',
                key: const ValueKey('lockoutMessage'),
                style: context.textTheme.bodyMedium?.copyWith(
                  color: context.colors.error,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: canTry ? _submit : null,
              child: state.busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Unlock'),
            ),
            if (state.biometricsEnabled) ...[
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: state.busy
                    ? null
                    : () => _bloc.add(const VaultBiometricUnlockRequested()),
                icon: const Icon(Icons.fingerprint_rounded),
                label: const Text('Use biometrics'),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            TextButton(
              onPressed: canTry ? _recover : null,
              child: const Text('Forgot PIN? Use recovery key'),
            ),
          ],
        ),
      ),
    );
  }
}
