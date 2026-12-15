import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/vault_models.dart';
import 'bloc/vault_gate_bloc.dart';
import 'bloc/vault_items_bloc.dart';
import 'vault_contents_view.dart';
import 'widgets/pin_field.dart';
import 'widgets/vault_dialogs.dart';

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
        VaultGateStatus.notSetUp => _SetupView(
          hasPendingMove: _pendingMove != null,
        ),
        VaultGateStatus.showRecoveryKey => const _RecoveryKeyView(),
        VaultGateStatus.locked => const _LockView(),
        VaultGateStatus.unlocked => BlocProvider(
          create: (_) => _createItemsBloc(),
          child: const VaultContentsView(),
        ),
      },
    );
  }
}

class _SetupView extends StatefulWidget {
  const _SetupView({required this.hasPendingMove});

  final bool hasPendingMove;

  @override
  State<_SetupView> createState() => _SetupViewState();
}

class _SetupViewState extends State<_SetupView> {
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

class _RecoveryKeyView extends StatefulWidget {
  const _RecoveryKeyView();

  @override
  State<_RecoveryKeyView> createState() => _RecoveryKeyViewState();
}

class _RecoveryKeyViewState extends State<_RecoveryKeyView> {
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

class _LockView extends StatefulWidget {
  const _LockView();

  @override
  State<_LockView> createState() => _LockViewState();
}

class _LockViewState extends State<_LockView> {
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
