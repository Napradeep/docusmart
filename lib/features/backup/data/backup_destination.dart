import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

/// Lets the user choose where a finished backup goes, through the system
/// dialog. Nothing is uploaded: the user picks a folder or storage provider
/// on their device.
abstract interface class BackupDestination {
  /// Returns true if the file was saved, false if the user cancelled.
  /// [file]'s name is offered as the default name.
  Future<bool> save(File file);
}

class PlatformBackupDestination implements BackupDestination {
  const PlatformBackupDestination();

  static const MethodChannel _ios = MethodChannel('docusmart/export');

  @override
  Future<bool> save(File file) async {
    if (Platform.isIOS) {
      // UIDocumentPickerViewController copies the file itself, so a large
      // backup is never loaded into memory.
      return await _ios.invokeMethod<bool>('exportFile', {'path': file.path}) ??
          false;
    }
    // Android: Storage Access Framework, written chunk by chunk.
    if (!FilePicker.supportsSaveFileFromStream) {
      throw UnsupportedError('Saving is not supported on this device');
    }
    final uri = await FilePicker.saveFileFromStream(
      fileName: file.uri.pathSegments.last,
      mimeType: 'application/zip',
      data: file.openRead().map(
        (chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk),
      ),
    );
    return uri != null;
  }
}
