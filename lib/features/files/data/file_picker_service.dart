import 'package:file_picker/file_picker.dart';

import '../domain/file_models.dart';

/// Opens the system file picker. No storage permission is needed: the
/// system grants access only to the files the user picks.
abstract interface class FilePickerService {
  /// Returns the picked files, or an empty list if the user cancelled.
  Future<List<ImportSource>> pickFiles();

  /// Returns picked images (photo library on iOS), or an empty list if the
  /// user cancelled.
  Future<List<ImportSource>> pickImages();

  /// Lets the user pick one backup (.zip) file, or returns null.
  Future<ImportSource?> pickBackupFile();

  /// Lets the user pick one PDF, or returns null.
  Future<ImportSource?> pickPdf();

  /// Removes the picker's own cached copies after import.
  Future<void> clearTemporaryFiles();
}

class PlatformFilePickerService implements FilePickerService {
  const PlatformFilePickerService();

  @override
  Future<List<ImportSource>> pickFiles() async {
    final files = await FilePicker.pickFiles();
    return [
      for (final file in files)
        ImportSource(name: file.name, openRead: file.readAsByteStream),
    ];
  }

  @override
  Future<List<ImportSource>> pickImages() async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
      // HEIC photos are converted to JPEG so every image can be processed.
      darwinOptions: const DarwinOptions(
        assetRepresentationMode: DarwinAssetRepresentationMode.compatible,
      ),
    );
    return [
      for (final file in files)
        ImportSource(name: file.name, openRead: file.readAsByteStream),
    ];
  }

  @override
  Future<ImportSource?> pickBackupFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    final file = files.firstOrNull;
    if (file == null) return null;
    return ImportSource(name: file.name, openRead: file.readAsByteStream);
  }

  @override
  Future<ImportSource?> pickPdf() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    final file = files.firstOrNull;
    if (file == null) return null;
    return ImportSource(name: file.name, openRead: file.readAsByteStream);
  }

  @override
  Future<void> clearTemporaryFiles() => FilePicker.clearTemporaryFiles();
}
