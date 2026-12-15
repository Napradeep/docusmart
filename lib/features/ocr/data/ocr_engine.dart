import 'dart:io';

import 'package:docusmart_ocr/docusmart_ocr.dart' as plugin;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/ocr_models.dart';

/// Recognises the text in one image file.
abstract interface class OcrEngine {
  /// Throws [UnreadableImageException] for images that cannot be decoded and
  /// [FailureException] with an [OcrFailure] when recognition fails.
  Future<String> recognize(String imagePath, OcrLanguage language);
}

/// English: ML Kit (Android) or Apple Vision (iOS), both bundled and
/// on-device. Tamil and Tamil + English: Tesseract with the language data
/// shipped in the app. Nothing is sent over the network.
class PlatformOcrEngine implements OcrEngine {
  PlatformOcrEngine(this._tessdata);

  final TessdataInstaller _tessdata;

  @override
  Future<String> recognize(String imagePath, OcrLanguage language) async {
    try {
      if (language == OcrLanguage.english) {
        return await plugin.DocusmartOcr.recognize(
          imagePath: imagePath,
          engine: plugin.NativeOcrEngine.latin,
        );
      }
      final dir = await _tessdata.ensureInstalled();
      return await plugin.DocusmartOcr.recognize(
        imagePath: imagePath,
        engine: plugin.NativeOcrEngine.tesseract,
        language: language.code,
        tessdataDir: dir,
      );
    } on plugin.NativeOcrException catch (error) {
      throw switch (error.code) {
        'IMAGE' => const UnreadableImageException(),
        'DATA' => const FailureException(
          OcrFailure('The language data for text recognition is missing.'),
        ),
        _ => const FailureException(OcrFailure()),
      };
    } on MissingPluginException {
      throw const FailureException(
        OcrFailure('Text recognition is not available on this device.'),
      );
    }
  }
}

/// Copies the bundled Tesseract language files from the app assets into a
/// private folder, because Tesseract reads them from the file system.
/// The folder is in app support storage, which is excluded from backups.
class TessdataInstaller {
  TessdataInstaller(this._baseDirectory, {AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  final Future<Directory> Function() _baseDirectory;
  final AssetBundle _bundle;

  /// Increase when the bundled language files change.
  static const int dataVersion = 1;
  static const List<String> languages = ['tam', 'eng'];

  Future<String>? _installing;

  /// Returns the folder that contains `tessdata/`.
  Future<String> ensureInstalled() async {
    final pending = _installing ??= _install();
    try {
      return await pending;
    } on Object {
      // A failed attempt may be retried later.
      if (identical(_installing, pending)) _installing = null;
      rethrow;
    }
  }

  Future<String> _install() async {
    final base = await _baseDirectory();
    final root = Directory(p.join(base.path, 'ocr'));
    final data = Directory(p.join(root.path, 'tessdata'));
    final marker = File(p.join(root.path, 'version'));
    final current =
        await marker.exists() &&
        (await marker.readAsString()).trim() == '$dataVersion' &&
        await _allPresent(data);
    if (current) return root.path;

    await data.create(recursive: true);
    for (final lang in languages) {
      final bytes = await _bundle.load('assets/tessdata/$lang.traineddata');
      final target = File(p.join(data.path, '$lang.traineddata'));
      final partial = File('${target.path}.part');
      await partial.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        flush: true,
      );
      await partial.rename(target.path);
    }
    await marker.writeAsString('$dataVersion', flush: true);
    return root.path;
  }

  Future<bool> _allPresent(Directory data) async {
    for (final lang in languages) {
      final file = File(p.join(data.path, '$lang.traineddata'));
      if (!await file.exists() || await file.length() == 0) return false;
    }
    return true;
  }
}
