import '../../../core/errors/result.dart';
import 'app_theme_mode.dart';

abstract interface class SettingsRepository {
  /// The saved theme mode, or [AppThemeMode.system] when none is saved.
  AppThemeMode loadThemeMode();

  Future<Result<void>> saveThemeMode(AppThemeMode mode);
}
