import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../domain/vault_models.dart';
import '../../domain/vault_repository.dart';

sealed class VaultViewerEvent extends Equatable {
  const VaultViewerEvent();

  @override
  List<Object?> get props => [];
}

final class VaultViewerStarted extends VaultViewerEvent {
  const VaultViewerStarted();
}

/// A touch on the viewer: keeps the vault from locking while reading.
final class VaultViewerActivity extends VaultViewerEvent {
  const VaultViewerActivity();
}

final class _VaultViewerLocked extends VaultViewerEvent {
  const _VaultViewerLocked();
}

enum VaultViewerStatus {
  loading,
  failure,
  ready,

  /// The vault locked: the viewer closes and the bytes are dropped.
  locked,
}

final class VaultViewerState extends Equatable {
  const VaultViewerState({
    this.status = VaultViewerStatus.loading,
    this.opened,
    this.failure,
  });

  final VaultViewerStatus status;

  /// The decrypted file, in memory only.
  final OpenedVaultItem? opened;
  final AppFailure? failure;

  @override
  List<Object?> get props => [status, opened, failure];
}

/// Decrypts one vault file into memory for viewing.
class VaultViewerBloc extends Bloc<VaultViewerEvent, VaultViewerState> {
  VaultViewerBloc({
    required this.itemId,
    required this._items,
    required this._security,
  }) : super(const VaultViewerState()) {
    on<VaultViewerStarted>(_onStarted);
    on<VaultViewerActivity>((event, emit) => _security.touch());
    on<_VaultViewerLocked>((event, emit) {
      _wipe();
      emit(const VaultViewerState(status: VaultViewerStatus.locked));
    });
    _subscription = _security.lockChanges.listen((unlocked) {
      if (!unlocked) add(const _VaultViewerLocked());
    });
  }

  final int itemId;
  final VaultItemsRepository _items;
  final VaultSecurityRepository _security;
  late final StreamSubscription<bool> _subscription;

  Future<void> _onStarted(
    VaultViewerStarted event,
    Emitter<VaultViewerState> emit,
  ) async {
    if (!_security.isUnlocked) {
      emit(const VaultViewerState(status: VaultViewerStatus.locked));
      return;
    }
    emit(const VaultViewerState());
    final result = await _items.open(itemId);
    // Locked while decrypting: do not show the file.
    if (!_security.isUnlocked || state.status == VaultViewerStatus.locked) {
      if (result case Ok(:final value)) {
        value.bytes.fillRange(0, value.bytes.length, 0);
      }
      emit(const VaultViewerState(status: VaultViewerStatus.locked));
      return;
    }
    emit(switch (result) {
      Ok(:final value) => VaultViewerState(
        status: VaultViewerStatus.ready,
        opened: value,
      ),
      Err(:final failure) => VaultViewerState(
        status: VaultViewerStatus.failure,
        failure: failure,
      ),
    });
  }

  void _wipe() {
    final bytes = state.opened?.bytes;
    bytes?.fillRange(0, bytes.length, 0);
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    // Overwrite the clear bytes before letting them go.
    _wipe();
    return super.close();
  }
}
