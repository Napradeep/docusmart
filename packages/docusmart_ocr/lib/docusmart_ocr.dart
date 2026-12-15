import 'package:flutter/services.dart';

/// Which native engine recognises the text.
enum NativeOcrEngine {
  /// English and other Latin-script text: ML Kit (Android), Vision (iOS).
  latin,

  /// Tesseract with the given language codes, for example `tam+eng`.
  tesseract,
}

/// Thrown when recognition fails. [code] is one of: `IMAGE` (unreadable
/// image), `DATA` (missing language data), `OCR` (engine error).
class NativeOcrException implements Exception {
  const NativeOcrException(this.code);

  final String code;

  @override
  String toString() => 'NativeOcrException($code)';
}

/// On-device text recognition. Runs off the main thread on both platforms.
abstract final class DocusmartOcr {
  static const MethodChannel _channel = MethodChannel('docusmart/ocr');

  /// Recognises text in the image at [imagePath].
  ///
  /// For [NativeOcrEngine.tesseract], [language] is a Tesseract language
  /// string and [tessdataDir] a folder containing `tessdata/`.
  static Future<String> recognize({
    required String imagePath,
    required NativeOcrEngine engine,
    String? language,
    String? tessdataDir,
  }) async {
    try {
      final text = await _channel.invokeMethod<String>('recognize', {
        'path': imagePath,
        'engine': engine.name,
        'language': language,
        'tessdataDir': tessdataDir,
      });
      return text ?? '';
    } on PlatformException catch (error) {
      throw NativeOcrException(error.code);
    }
  }
}
