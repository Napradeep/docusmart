import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../domain/vault_models.dart';
import '../../domain/vault_repository.dart';

sealed class VaultGateEvent extends Equatable {
  const VaultGateEvent();

  @override
  List<Object?> get props => [];
}

final class VaultGateStarted extends VaultGateEvent {
  const VaultGateStarted();
}

final class VaultSetupRequested extends VaultGateEvent {
  const VaultSetupRequested(this.pin);

  final String pin;

  @override
  List<Object?> get props => [pin];
}

/// The user confirmed they saved the recovery key.
final class VaultRecoveryKeySaved extends VaultGateEvent {
  const VaultRecoveryKeySaved();
}

final class VaultPinSubmitted extends VaultGateEvent {
  const VaultPinSubmitted(this.pin);

  final String pin;

  @override
  List<Object?> get props => [pin];
}

final class VaultBiometricUnlockRequested extends VaultGateEvent {
  const VaultBiometricUnlockRequested();
}

final class VaultRecoverySubmitted extends VaultGateEvent {
  const VaultRecoverySubmitted({
    required this.recoveryKey,
    required this.newPin,
  });

  final String recoveryKey;
  final String newPin;

  @override
  List<Object?> get props => [recoveryKey, newPin];
}

final class VaultPinChangeRequested extends VaultGateEvent {
  const VaultPinChangeRequested({
    required this.currentPin,
    required this.newPin,
  });

  final String currentPin;
  final String newPin;

  @override
  List<Object?> get props => [currentPin, newPin];
}

final class VaultBiometricsToggled extends VaultGateEvent {
  const VaultBiometricsToggled(this.enabled);

  final bool enabled;

  @override
  List<Object?> get props => [enabled];
}

final class VaultLockRequested extends VaultGateEvent {
  const VaultLockRequested();
}

final class VaultEraseRequested extends VaultGateEvent {
  const VaultEraseRequested();
}

/// Any touch on a vault screen: keeps the vault from locking while in use.
final class VaultActivity extends VaultGateEvent {
  const VaultActivity();
}

final class _VaultLockChanged extends VaultGateEvent {
  const _VaultLockChanged(this.unlocked);

  final bool unlocked;

  @override
  List<Object?> get props => [unlocked];
}

enum VaultGateStatus {
  loading,
  failure,
  notSetUp,

  /// Setup finished: the recovery key must be shown before continuing.
  showRecoveryKey,
  locked,
  unlocked,
}

final class VaultMessage extends Equatable {
  const VaultMessage(this.id, this.text, {this.isError = false});

  final int id;
  final String text;
  final bool isError;

  @override
  List<Object?> get props => [id, text, isError];
}

final class VaultGateState extends Equatable {
  const VaultGateState({
    this.status = VaultGateStatus.loading,
    this.busy = false,
    this.lockedUntil,
    this.attemptsLeft,
    this.recoveryKey,
    this.biometricsSupported = false,
    this.biometricsEnabled = false,
    this.failure,
    this.message,
    this.pinError,
  });

  final VaultGateStatus status;

  /// A PIN is being checked (Argon2id takes about a second).
  final bool busy;
  final DateTime? lockedUntil;

  /// Wrong attempts left before delays start; null when unknown.
  final int? attemptsLeft;

  /// Shown once, right after setup.
  final String? recoveryKey;
  final bool biometricsSupported;
  final bool biometricsEnabled;
  final AppFailure? failure;
  final VaultMessage? message;

  /// Inline error for the PIN field (wrong PIN, blocked).
  final String? pinError;

  VaultGateState copyWith({
    VaultGateStatus? status,
    bool? busy,
    DateTime? Function()? lockedUntil,
    int? Function()? attemptsLeft,
    String? Function()? recoveryKey,
    bool? biometricsSupported,
    bool? biometricsEnabled,
    AppFailure? Function()? failure,
    VaultMessage? message,
    String? Function()? pinError,
  }) => VaultGateState(
    status: status ?? this.status,
    busy: busy ?? this.busy,
    lockedUntil: lockedUntil == null ? this.lockedUntil : lockedUntil(),
    attemptsLeft: attemptsLeft == null ? this.attemptsLeft : attemptsLeft(),
    recoveryKey: recoveryKey == null ? this.recoveryKey : recoveryKey(),
    biometricsSupported: biometricsSupported ?? this.biometricsSupported,
    biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
    failure: failure == null ? this.failure : failure(),
    message: message ?? this.message,
    pinError: pinError == null ? this.pinError : pinError(),
  );

  @override
  List<Object?> get props => [
    status,
    busy,
    lockedUntil,
    attemptsLeft,
    recoveryKey,
    biometricsSupported,
    biometricsEnabled,
    failure,
    message,
    pinError,
  ];
}

/// Setup, unlocking and vault security settings.
class VaultGateBloc extends Bloc<VaultGateEvent, VaultGateState> {
  VaultGateBloc(this._repository) : super(const VaultGateState()) {
    on<VaultGateStarted>(_onStarted, transformer: droppable());
    on<VaultSetupRequested>(_onSetup, transformer: droppable());
    on<VaultRecoveryKeySaved>(_onRecoveryKeySaved);
    on<VaultPinSubmitted>(_onPin, transformer: droppable());
    on<VaultBiometricUnlockRequested>(_onBiometric, transformer: droppable());
    on<VaultRecoverySubmitted>(_onRecovery, transformer: droppable());
    on<VaultPinChangeRequested>(_onChangePin, transformer: droppable());
    on<VaultBiometricsToggled>(_onToggleBiometrics, transformer: droppable());
    on<VaultLockRequested>((event, emit) => _repository.lock());
    on<VaultEraseRequested>(_onErase, transformer: droppable());
    on<VaultActivity>((event, emit) => _repository.touch());
    on<_VaultLockChanged>(_onLockChanged);
    _subscription = _repository.lockChanges.listen(
      (unlocked) => add(_VaultLockChanged(unlocked)),
    );
  }

  final VaultSecurityRepository _repository;
  late final StreamSubscription<bool> _subscription;
  int _messageId = 0;

  VaultMessage _message(String text, {bool isError = false}) =>
      VaultMessage(++_messageId, text, isError: isError);

  Future<void> _onStarted(
    VaultGateStarted event,
    Emitter<VaultGateState> emit,
  ) async {
    emit(state.copyWith(status: VaultGateStatus.loading, failure: () => null));
    await _refresh(emit);
  }

  Future<void> _refresh(Emitter<VaultGateState> emit) async {
    final result = await _repository.overview();
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            status: switch (value.status) {
              VaultStatus.notSetUp => VaultGateStatus.notSetUp,
              VaultStatus.locked => VaultGateStatus.locked,
              VaultStatus.unlocked => VaultGateStatus.unlocked,
            },
            lockedUntil: () => value.lockedUntil,
            biometricsSupported: value.biometricsSupported,
            biometricsEnabled: value.biometricsEnabled,
            failure: () => null,
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            status: VaultGateStatus.failure,
            failure: () => failure,
          ),
        );
    }
  }

  Future<void> _onSetup(
    VaultSetupRequested event,
    Emitter<VaultGateState> emit,
  ) async {
    if (state.status != VaultGateStatus.notSetUp || state.busy) return;
    emit(state.copyWith(busy: true));
    final result = await _repository.setUp(event.pin);
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            busy: false,
            status: VaultGateStatus.showRecoveryKey,
            recoveryKey: () => value,
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            busy: false,
            message: _message(failure.message, isError: true),
          ),
        );
    }
  }

  void _onRecoveryKeySaved(
    VaultRecoveryKeySaved event,
    Emitter<VaultGateState> emit,
  ) {
    if (state.status != VaultGateStatus.showRecoveryKey) return;
    emit(
      state.copyWith(
        status: _repository.isUnlocked
            ? VaultGateStatus.unlocked
            : VaultGateStatus.locked,
        recoveryKey: () => null,
      ),
    );
  }

  Future<void> _onPin(
    VaultPinSubmitted event,
    Emitter<VaultGateState> emit,
  ) async {
    if (state.status != VaultGateStatus.locked || state.busy) return;
    emit(state.copyWith(busy: true, pinError: () => null));
    _applyUnlock(emit, await _repository.unlockWithPin(event.pin));
  }

  Future<void> _onRecovery(
    VaultRecoverySubmitted event,
    Emitter<VaultGateState> emit,
  ) async {
    if (state.status != VaultGateStatus.locked || state.busy) return;
    emit(state.copyWith(busy: true, pinError: () => null));
    final result = await _repository.unlockWithRecoveryKey(
      event.recoveryKey,
      event.newPin,
    );
    _applyUnlock(emit, result, recovery: true);
  }

  void _applyUnlock(
    Emitter<VaultGateState> emit,
    Result<UnlockResult> result, {
    bool recovery = false,
  }) {
    switch (result) {
      case Ok(value: UnlockSucceeded()):
        emit(
          state.copyWith(
            busy: false,
            status: VaultGateStatus.unlocked,
            lockedUntil: () => null,
            attemptsLeft: () => null,
            pinError: () => null,
            message: recovery ? _message('New PIN set. Vault unlocked.') : null,
          ),
        );
      case Ok(value: UnlockRejected(:final attemptsLeft, :final lockedUntil)):
        final what = recovery ? 'recovery key' : 'PIN';
        emit(
          state.copyWith(
            busy: false,
            attemptsLeft: () => attemptsLeft,
            lockedUntil: () => lockedUntil,
            pinError: () => lockedUntil != null
                ? 'Wrong $what. Too many attempts: wait before trying again.'
                : attemptsLeft <= 2
                ? 'Wrong $what. $attemptsLeft '
                      '${attemptsLeft == 1 ? 'try' : 'tries'} left before a delay.'
                : 'Wrong $what.',
          ),
        );
      case Ok(value: UnlockBlocked(:final until)):
        emit(
          state.copyWith(
            busy: false,
            lockedUntil: () => until,
            pinError: () => 'Too many wrong attempts. Wait, then try again.',
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            busy: false,
            message: _message(failure.message, isError: true),
          ),
        );
    }
  }

  Future<void> _onBiometric(
    VaultBiometricUnlockRequested event,
    Emitter<VaultGateState> emit,
  ) async {
    if (state.status != VaultGateStatus.locked ||
        state.busy ||
        !state.biometricsEnabled) {
      return;
    }
    emit(state.copyWith(busy: true));
    final result = await _repository.unlockWithBiometrics();
    switch (result) {
      case Ok():
        emit(state.copyWith(busy: false, status: VaultGateStatus.unlocked));
      case Err(:final failure):
        emit(state.copyWith(busy: false));
        // The key may have been switched off as stale; refresh the option.
        await _refresh(emit);
        emit(state.copyWith(message: _message(failure.message, isError: true)));
    }
  }

  Future<void> _onChangePin(
    VaultPinChangeRequested event,
    Emitter<VaultGateState> emit,
  ) async {
    if (state.status != VaultGateStatus.unlocked || state.busy) return;
    emit(state.copyWith(busy: true));
    final result = await _repository.changePin(event.currentPin, event.newPin);
    emit(
      state.copyWith(
        busy: false,
        message: switch (result) {
          Ok() => _message('PIN changed.'),
          Err(:final failure) => _message(failure.message, isError: true),
        },
      ),
    );
  }

  Future<void> _onToggleBiometrics(
    VaultBiometricsToggled event,
    Emitter<VaultGateState> emit,
  ) async {
    if (state.status != VaultGateStatus.unlocked || state.busy) return;
    emit(state.copyWith(busy: true));
    final result = await _repository.setBiometricsEnabled(event.enabled);
    switch (result) {
      case Ok():
        emit(
          state.copyWith(
            busy: false,
            biometricsEnabled: event.enabled,
            message: _message(
              event.enabled
                  ? 'Biometric unlock turned on.'
                  : 'Biometric unlock turned off.',
            ),
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            busy: false,
            message: _message(failure.message, isError: true),
          ),
        );
    }
  }

  Future<void> _onErase(
    VaultEraseRequested event,
    Emitter<VaultGateState> emit,
  ) async {
    if (state.busy) return;
    emit(state.copyWith(busy: true));
    final result = await _repository.erase();
    emit(state.copyWith(busy: false));
    switch (result) {
      case Ok():
        await _refresh(emit);
        emit(
          state.copyWith(
            attemptsLeft: () => null,
            pinError: () => null,
            message: _message('The vault was erased.'),
          ),
        );
      case Err(:final failure):
        emit(state.copyWith(message: _message(failure.message, isError: true)));
    }
  }

  Future<void> _onLockChanged(
    _VaultLockChanged event,
    Emitter<VaultGateState> emit,
  ) async {
    // Locking from anywhere (timeout, background) returns to the lock
    // screen; during setup the recovery key screen stays until confirmed.
    if (!event.unlocked && state.status == VaultGateStatus.unlocked) {
      emit(
        state.copyWith(status: VaultGateStatus.locked, pinError: () => null),
      );
      await _refresh(emit);
    }
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    return super.close();
  }
}
