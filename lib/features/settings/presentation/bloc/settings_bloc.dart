import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../domain/app_theme_mode.dart';
import '../../domain/settings_repository.dart';

part 'settings_event.dart';
part 'settings_state.dart';

/// App-wide settings. Lives for the whole app session.
class SettingsBloc extends Bloc<SettingsEvent, SettingsState> {
  SettingsBloc(this._repository) : super(const SettingsState()) {
    on<SettingsStarted>(_onStarted, transformer: droppable());
    on<ThemeModeChanged>(_onThemeModeChanged, transformer: sequential());
  }

  final SettingsRepository _repository;

  void _onStarted(SettingsStarted event, Emitter<SettingsState> emit) {
    emit(state.copyWith(themeMode: _repository.loadThemeMode()));
  }

  Future<void> _onThemeModeChanged(
    ThemeModeChanged event,
    Emitter<SettingsState> emit,
  ) async {
    if (event.mode == state.themeMode) return;
    final previous = state.themeMode;
    // Apply immediately; roll back if it cannot be saved.
    emit(state.copyWith(themeMode: event.mode, failure: () => null));
    final result = await _repository.saveThemeMode(event.mode);
    if (result case Err(:final failure)) {
      emit(state.copyWith(themeMode: previous, failure: () => failure));
    }
  }
}
