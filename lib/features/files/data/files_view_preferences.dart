import '../../../core/constants/app_constants.dart';
import '../../../core/services/preferences_service.dart';
import '../../../shared/models/library_models.dart';

/// Remembers the Files view mode and sort order between sessions.
class FilesViewPreferences {
  const FilesViewPreferences(this._prefs);

  final PreferencesStore _prefs;

  FileViewMode get viewMode =>
      FileViewMode.values.asNameMap()[_prefs.getString(
        PreferenceKeys.filesViewMode,
      )] ??
      FileViewMode.list;

  FileSort get sort => FileSort(
    field:
        SortField.values.asNameMap()[_prefs.getString(
          PreferenceKeys.filesSortField,
        )] ??
        SortField.name,
    ascending: _prefs.getString(PreferenceKeys.filesSortAscending) != 'false',
  );

  Future<void> saveViewMode(FileViewMode mode) =>
      _prefs.setString(PreferenceKeys.filesViewMode, mode.name);

  Future<void> saveSort(FileSort sort) async {
    await _prefs.setString(PreferenceKeys.filesSortField, sort.field.name);
    await _prefs.setString(
      PreferenceKeys.filesSortAscending,
      sort.ascending.toString(),
    );
  }
}
