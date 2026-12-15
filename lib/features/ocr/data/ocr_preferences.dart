import '../../../core/constants/app_constants.dart';
import '../../../core/services/preferences_service.dart';
import '../domain/ocr_models.dart';

/// Remembers the last OCR language.
class OcrPreferences {
  const OcrPreferences(this._prefs);

  final PreferencesStore _prefs;

  OcrLanguage get language =>
      OcrLanguage.fromCode(_prefs.getString(PreferenceKeys.ocrLanguage));

  Future<void> saveLanguage(OcrLanguage language) =>
      _prefs.setString(PreferenceKeys.ocrLanguage, language.code);
}
