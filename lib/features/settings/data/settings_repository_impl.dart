import '../../../core/constants/app_constants.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/preferences_service.dart';
import '../domain/app_theme_mode.dart';
import '../domain/settings_repository.dart';

class SettingsRepositoryImpl implements SettingsRepository {
  const SettingsRepositoryImpl(this._prefs, this._errors);

  final PreferencesStore _prefs;
  final ErrorMapper _errors;

  @override
  AppThemeMode loadThemeMode() {
    final stored = _prefs.getString(PreferenceKeys.themeMode);
    return AppThemeMode.values.asNameMap()[stored] ?? AppThemeMode.system;
  }

  @override
  Future<Result<void>> saveThemeMode(AppThemeMode mode) => _errors.guard(
    'saveThemeMode',
    () => _prefs.setString(PreferenceKeys.themeMode, mode.name),
  );
}
