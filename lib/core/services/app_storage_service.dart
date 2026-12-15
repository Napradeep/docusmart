import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../constants/app_constants.dart';
import '../errors/app_exception.dart';
import 'app_logger.dart';

/// Supplies the base directories. Replaced by temporary folders in tests.
abstract interface class StorageDirectories {
  /// Private, persistent directory that holds the `DocuSmart` root.
  Future<Directory> documentsBase();

  /// Private directory that holds the SQLite database.
  Future<Directory> databaseBase();

  /// Directory for disposable temporary files.
  Future<Directory> cacheBase();
}

class PlatformStorageDirectories implements StorageDirectories {
  const PlatformStorageDirectories();

  @override
  Future<Directory> documentsBase() => getApplicationDocumentsDirectory();

  @override
  Future<Directory> databaseBase() => getApplicationSupportDirectory();

  @override
  Future<Directory> cacheBase() => getTemporaryDirectory();
}

/// Marks a directory so the OS does not copy it to cloud backups.
abstract interface class BackupExclusion {
  Future<void> exclude(Directory directory);
}

/// On iOS, sets `NSURLIsExcludedFromBackupKey` through a small native
/// channel (see `ios/Runner/AppDelegate.swift`). Android cloud backup is
/// disabled in the manifest instead, so nothing is needed there.
class PlatformBackupExclusion implements BackupExclusion {
  const PlatformBackupExclusion();

  static const MethodChannel _channel = MethodChannel('docusmart/storage');

  @override
  Future<void> exclude(Directory directory) async {
    if (!Platform.isIOS) return;
    await _channel.invokeMethod<bool>('excludeFromBackup', {
      'path': directory.path,
    });
  }
}

/// Owns the app's private file storage.
///
/// The database stores paths relative to [root], because the absolute iOS
/// container path changes between installs and updates.
class AppStorageService {
  AppStorageService({
    required this._directories,
    required this._backupExclusion,
    required this._logger,
  });

  final StorageDirectories _directories;
  final BackupExclusion _backupExclusion;
  final AppLogger _logger;

  static final Random _random = Random.secure();

  Directory? _root;
  Directory? _temp;
  Directory? _databaseDir;

  bool get isInitialized => _root != null;

  /// Absolute `DocuSmart` root directory.
  Directory get root {
    final root = _root;
    if (root == null) {
      throw StateError('AppStorageService.init() has not been called.');
    }
    return root;
  }

  /// Temporary working directory, emptied at every [init].
  Directory get tempDir {
    final temp = _temp;
    if (temp == null) {
      throw StateError('AppStorageService.init() has not been called.');
    }
    return temp;
  }

  /// Creates the folder layout and clears leftover temporary files.
  Future<void> init() async {
    final base = await _directories.documentsBase();
    final root = Directory(p.join(base.path, StorageFolder.rootName));
    await root.create(recursive: true);
    for (final folder in StorageFolder.values) {
      await Directory(p.join(root.path, folder.dirName)).create();
    }
    // The database holds file names and OCR text, so it is excluded too.
    final databaseDir = await _directories.databaseBase();
    await databaseDir.create(recursive: true);
    for (final dir in [root, databaseDir]) {
      try {
        await _backupExclusion.exclude(dir);
      } on Object catch (error) {
        // Not fatal: the app works; files may only end up in device backups.
        _logger.warning('Could not exclude storage from backup', error: error);
      }
    }

    final cache = await _directories.cacheBase();
    final temp = Directory(p.join(cache.path, AppConstants.tempFolderName));
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
    await temp.create(recursive: true);

    _root = root;
    _temp = temp;
    _databaseDir = databaseDir;
  }

  /// Absolute directory for a [StorageFolder].
  Directory folder(StorageFolder folder) =>
      Directory(p.join(root.path, folder.dirName));

  /// Converts a stored relative path into an absolute [File].
  ///
  /// Throws [PathTraversalException] when [relativePath] is absolute or
  /// escapes the storage root (for example `../../etc`).
  File resolve(String relativePath) => File(_resolvePath(relativePath));

  /// Converts an absolute path inside [root] into a relative path for
  /// storing in the database. Always uses `/` as separator.
  String toRelative(String absolutePath) {
    final normalized = p.normalize(p.absolute(absolutePath));
    if (!p.isWithin(root.path, normalized)) {
      throw const PathTraversalException();
    }
    return p.posix.joinAll(p.split(p.relative(normalized, from: root.path)));
  }

  /// Relative path for [fileName] inside [folder].
  String relativePathFor(StorageFolder folder, String fileName) {
    final relative = p.posix.join(folder.dirName, fileName);
    // Validates the result, rejecting names such as "../x".
    _resolvePath(relative);
    return relative;
  }

  /// A new random file name such as `3f9c…e1.pdf`.
  ///
  /// Files are stored under random names; the user-visible name lives only
  /// in the database. Renaming and moving are then pure database updates,
  /// and no user text (any script, any length) ever reaches the file system.
  String newStorageFileName(String extension) {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final safeExt = RegExp(r'^[a-z0-9]{1,10}$').hasMatch(extension)
        ? '.$extension'
        : '';
    return '$hex$safeExt';
  }

  /// Creates a new, empty, uniquely named folder inside [tempDir].
  Future<Directory> createTempSubdir(String prefix) =>
      tempDir.createTemp('$prefix-');

  /// Total size in bytes of everything under [root]. Runs in a background
  /// isolate: with thousands of files the walk would otherwise slow the
  /// UI on every library change.
  Future<int> usedBytes() {
    final rootPath = root.path;
    return Isolate.run(() => _sumFileSizes(rootPath));
  }

  /// Bytes used by each storage folder, the database and temporary files.
  /// Runs in a background isolate.
  Future<StorageUsage> usage() {
    final folders = {for (final f in StorageFolder.values) f: folder(f).path};
    final databasePath = _databaseDir?.path;
    final tempPath = tempDir.path;
    return Isolate.run(
      () => StorageUsage(
        folders: {
          for (final entry in folders.entries)
            entry.key: _sumFileSizes(entry.value),
        },
        databaseBytes: databasePath == null ? 0 : _sumFileSizes(databasePath),
        temporaryBytes: _sumFileSizes(tempPath),
      ),
    );
  }

  /// Deletes temporary files older than [olderThan], so work in progress
  /// is never removed. Returns the bytes freed.
  Future<int> clearTemporaryFiles({
    Duration olderThan = const Duration(minutes: 10),
  }) async {
    final cutoff = DateTime.now().subtract(olderThan);
    var freed = 0;
    await for (final entity in tempDir.list(followLinks: false)) {
      try {
        final stat = await entity.stat();
        if (stat.modified.isAfter(cutoff)) continue;
        final size = entity is Directory
            ? await Isolate.run(() => _sumFileSizes(entity.path))
            : stat.size;
        await entity.delete(recursive: true);
        freed += size;
      } on FileSystemException catch (error) {
        _logger.warning('Could not remove a temporary file', error: error);
      }
    }
    return freed;
  }

  static int _sumFileSizes(String rootPath) {
    var total = 0;
    final Iterable<FileSystemEntity> entries;
    try {
      entries = Directory(rootPath)
          .listSync(recursive: true, followLinks: false);
    } on FileSystemException {
      return 0;
    }
    for (final entity in entries) {
      if (entity is! File) continue;
      // A file removed while counting reports type notFound and size -1.
      final stat = entity.statSync();
      if (stat.type == FileSystemEntityType.file && stat.size > 0) {
        total += stat.size;
      }
    }
    return total;
  }

  String _resolvePath(String relativePath) {
    if (relativePath.trim().isEmpty ||
        p.posix.isAbsolute(relativePath) ||
        p.isAbsolute(relativePath)) {
      throw const PathTraversalException();
    }
    final parts = p.posix.split(relativePath);
    final resolved = p.normalize(p.joinAll([root.path, ...parts]));
    if (!p.isWithin(root.path, resolved)) {
      throw const PathTraversalException();
    }
    return resolved;
  }
}

/// Bytes used in app storage, by area.
class StorageUsage {
  const StorageUsage({
    required this.folders,
    required this.databaseBytes,
    required this.temporaryBytes,
  });

  final Map<StorageFolder, int> folders;
  final int databaseBytes;
  final int temporaryBytes;

  int get totalBytes =>
      folders.values.fold(0, (sum, bytes) => sum + bytes) +
      databaseBytes +
      temporaryBytes;
}
