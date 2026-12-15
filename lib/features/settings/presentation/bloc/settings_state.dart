part of 'settings_bloc.dart';

final class SettingsState extends Equatable {
  const SettingsState({this.themeMode = AppThemeMode.system, this.failure});

  final AppThemeMode themeMode;

  /// Set when saving failed; cleared on the next change.
  final AppFailure? failure;

  SettingsState copyWith({
    AppThemeMode? themeMode,
    AppFailure? Function()? failure,
  }) {
    return SettingsState(
      themeMode: themeMode ?? this.themeMode,
      failure: failure == null ? this.failure : failure(),
    );
  }

  @override
  List<Object?> get props => [themeMode, failure];
}
