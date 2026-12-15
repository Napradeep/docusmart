import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:flutter/services.dart';

import '../../../core/errors/app_exception.dart';

/// The platform document scanner: camera with edge detection, automatic and
/// manual crop, and perspective correction.
abstract interface class DocumentScannerService {
  /// Returns the scanned page images (in a cache the plugin owns), or null
  /// if the user cancelled. Throws [ScannerException] when the scanner
  /// cannot run.
  Future<List<String>?> scan({required int maxPages});
}

/// Android: Google's on-device ML Kit document scanner, or the plugin's own
/// camera-and-crop screen when Google Play services is missing.
/// iOS: Apple VisionKit document camera.
class PlatformDocumentScannerService implements DocumentScannerService {
  const PlatformDocumentScannerService();

  static const String permissionDeniedMessage =
      'Camera access is turned off for DocuSmart. Allow it in your device '
      'settings, or choose images instead.';
  static const String unavailableMessage =
      'The scanner could not start on this device. You can choose images '
      'instead.';

  @override
  Future<List<String>?> scan({required int maxPages}) async {
    try {
      final result = await CunningDocumentScanner.scanDocuments(
        noOfPages: maxPages,
        iosScannerOptions: IosScannerOptions(
          imageFormat: IosImageFormat.jpg,
          jpgCompressionQuality: 0.9,
          // DocuSmart's own editor offers the filters.
          showFilterBar: false,
        ),
      );
      return result?.images;
    } on CunningDocumentScannerException catch (error) {
      throw ScannerException(
        error.code == 'permission_denied'
            ? permissionDeniedMessage
            : unavailableMessage,
      );
    } on PlatformException {
      throw const ScannerException(unavailableMessage);
    } on MissingPluginException {
      throw const ScannerException(unavailableMessage);
    }
  }
}
