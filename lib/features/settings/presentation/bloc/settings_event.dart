part of 'settings_bloc.dart';

sealed class SettingsEvent extends Equatable {
  const SettingsEvent();

  @override
  List<Object?> get props => [];
}

/// Loads saved settings. Dispatched once at app start.
final class SettingsStarted extends SettingsEvent {
  const SettingsStarted();
}

final class ThemeModeChanged extends SettingsEvent {
  const ThemeModeChanged(this.mode);

  final AppThemeMode mode;

  @override
  List<Object?> get props => [mode];
}
