import 'dart:io';
import 'dart:ui';

import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/services/app_logger.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/core/services/external_file_services.dart';
import 'package:docusmart/core/services/preferences_service.dart';
import 'package:docusmart/core/services/thumbnail_cache.dart';
import 'package:docusmart/features/files/data/file_picker_service.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/features/scanner/data/document_scanner_service.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:image/image.dart' as img;
import 'package:logger/logger.dart';
import 'package:path/path.dart' as p;

AppLogger silentLogger() => AppLogger(logger: Logger(level: Level.off));

AppDatabase inMemoryDatabase() => AppDatabase(
  DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
);

/// Real directories inside a fresh system temp folder.
class TempStorageDirectories implements StorageDirectories {
  TempStorageDirectories(this.base);

  final Directory base;

  static Future<TempStorageDirectories> create() async =>
      TempStorageDirectories(
        await Directory.systemTemp.createTemp('docusmart_test_'),
      );

  @override
  Future<Directory> documentsBase() async =>
      Directory(p.join(base.path, 'documents'));

  @override
  Future<Directory> databaseBase() async =>
      Directory(p.join(base.path, 'support'));

  @override
  Future<Directory> cacheBase() async => Directory(p.join(base.path, 'cache'));

  Future<void> dispose() async {
    if (await base.exists()) await base.delete(recursive: true);
  }
}

/// Records which directories were excluded; can be told to fail.
class RecordingBackupExclusion implements BackupExclusion {
  RecordingBackupExclusion({this.fail = false});

  final bool fail;
  final List<String> excluded = [];

  @override
  Future<void> exclude(Directory directory) async {
    if (fail) throw const FileSystemException('exclude failed');
    excluded.add(directory.path);
  }
}

class InMemoryPreferencesStore implements PreferencesStore {
  InMemoryPreferencesStore({
    Map<String, String>? initial,
    this.failWrites = false,
  }) : values = {...?initial};

  final Map<String, String> values;
  bool failWrites;

  @override
  String? getString(String key) => values[key];

  @override
  Future<void> setString(String key, String value) async {
    if (failWrites) throw const FileSystemException('write failed');
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async => values.remove(key);
}

/// Returns the given files from the "picker".
class FakeFilePickerService implements FilePickerService {
  List<ImportSource> next = [];
  bool fail = false;
  int clearCalls = 0;

  @override
  Future<List<ImportSource>> pickFiles() async {
    if (fail) throw StateError('picker unavailable');
    return next;
  }

  /// Returned by [pickImages].
  List<ImportSource> nextImages = [];

  @override
  Future<List<ImportSource>> pickImages() async {
    if (fail) throw StateError('picker unavailable');
    return nextImages;
  }

  /// Returned by [pickBackupFile].
  ImportSource? nextBackup;

  @override
  Future<ImportSource?> pickBackupFile() async {
    if (fail) throw StateError('picker unavailable');
    return nextBackup;
  }

  /// Returned by [pickPdf].
  ImportSource? nextPdf;

  @override
  Future<ImportSource?> pickPdf() async {
    if (fail) throw StateError('picker unavailable');
    return nextPdf;
  }

  @override
  Future<void> clearTemporaryFiles() async => clearCalls++;
}

/// Returns copies of prepared image files as "scanned" pages.
class FakeDocumentScanner implements DocumentScannerService {
  FakeDocumentScanner(this.cacheDir);

  /// Where the "plugin" writes its pages, like the real plugin cache.
  final Directory cacheDir;

  /// Image bytes for each page of the next scan; null means cancelled.
  List<List<int>>? nextPages;
  ScannerException? error;
  int calls = 0;

  @override
  Future<List<String>?> scan({required int maxPages}) async {
    calls++;
    final error = this.error;
    if (error != null) throw error;
    final pages = nextPages;
    if (pages == null) return null;
    await cacheDir.create(recursive: true);
    return [
      for (final (i, bytes) in pages.indexed)
        (await File(p.join(cacheDir.path, 'scan_${calls}_$i.png'))
                .writeAsBytes(bytes))
            .path,
    ];
  }
}

/// A small PNG test image: [width] x [height], one solid colour.
List<int> pngBytes({
  int width = 40,
  int height = 60,
  int r = 200,
  int g = 120,
  int b = 40,
}) {
  final image = img.Image(width: width, height: height)
    ..clear(img.ColorRgb8(r, g, b));
  return img.encodePng(image);
}

ImportSource imageSource(String name, List<int> bytes) =>
    ImportSource(name: name, openRead: () => Stream.value(bytes));

class FakeShareService implements ShareService {
  final List<List<File>> shared = [];

  /// File contents at the moment of sharing (files may be deleted after).
  final List<List<int>> sharedBytes = [];
  final List<String> sharedMimeTypes = [];

  @override
  Future<void> shareFiles(
    List<File> files, {
    required List<String> mimeTypes,
    Rect? origin,
  }) async {
    shared.add(files);
    sharedMimeTypes.addAll(mimeTypes);
    for (final file in files) {
      if (file.existsSync()) sharedBytes.add(file.readAsBytesSync());
    }
  }
}

class FakeAppLauncher implements ExternalAppLauncher {
  ExternalOpenResult result = ExternalOpenResult.opened;
  final List<File> opened = [];

  @override
  Future<ExternalOpenResult> open(File file, {required String mimeType}) async {
    opened.add(file);
    return result;
  }
}

ImportSource textSource(String name, String content) =>
    ImportSource(name: name, openRead: () => Stream.value(content.codeUnits));

/// Records thumbnail requests; returns [result] (null: "cannot draw").
class FakeThumbnailRenderer implements ThumbnailRenderer {
  Uint8List? result;
  final List<String> paths = [];

  @override
  Future<Uint8List?> render(
    String path,
    DocumentFileType type,
    int maxSide,
  ) async {
    paths.add(path);
    return result;
  }
}
