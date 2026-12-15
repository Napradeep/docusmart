/// App-wide constant values. Nothing here may depend on Flutter or I/O.
abstract final class AppConstants {
  static const String appName = 'DocuSmart';
  static const String appFullName = 'DocuSmart - Document Assistant';
  static const String tagline = 'Your Documents. One Smart Place.';

  /// Shown in Settings and the licences page. Keep in step with `version`
  /// in pubspec.yaml.
  static const String version = '1.0.0';

  /// File name of the SQLite database (stored in the app support directory).
  static const String databaseName = 'docusmart';

  /// Name of the temporary working folder inside the system cache directory.
  /// It is emptied on every app start.
  static const String tempFolderName = 'docusmart_tmp';

  /// Default page size for paginated lists.
  static const int pageSize = 50;
}

/// Names of the folders inside the app's private storage root.
///
/// Layout inside the app documents directory:
/// `DocuSmart/{Documents,Scanned,Converted,Exports,Backups,Vault}`.
enum StorageFolder {
  documents('Documents'),
  scanned('Scanned'),
  converted('Converted'),
  exports('Exports'),
  backups('Backups'),
  vault('Vault');

  const StorageFolder(this.dirName);

  final String dirName;

  static const String rootName = 'DocuSmart';
}

/// Keys used in shared_preferences. Keep every key here so the allow-list
/// passed to `SharedPreferencesWithCache` stays complete.
abstract final class PreferenceKeys {
  static const String themeMode = 'settings.theme_mode';
  static const String filesViewMode = 'files.view_mode';
  static const String filesSortField = 'files.sort_field';
  static const String filesSortAscending = 'files.sort_ascending';
  static const String ocrLanguage = 'ocr.language';

  static const Set<String> all = {
    themeMode,
    filesViewMode,
    filesSortField,
    filesSortAscending,
    ocrLanguage,
  };
}
