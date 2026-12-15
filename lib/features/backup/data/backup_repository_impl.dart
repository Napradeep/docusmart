import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_storage_service.dart';
import '../../../core/services/disk_space.dart';
import '../../../core/services/preferences_service.dart';
import '../../../core/utils/cancel_token.dart';
import '../../../core/utils/file_name_utils.dart';
import '../../../shared/models/document_enums.dart';
import '../../files/data/file_picker_service.dart';
import '../../vault/data/vault_config.dart';
import '../../vault/data/vault_security_repository_impl.dart';
import '../domain/backup_models.dart';
import '../domain/backup_repository.dart';
import 'backup_archiver.dart';
import 'backup_destination.dart';
import 'backup_format.dart';

/// A backup that was picked and fully checked, waiting for "Restore".
final class _Pending {
  const _Pending({
    required this.dir,
    required this.stagingDir,
    required this.fileName,
    required this.manifest,
    required this.library,
    required this.settings,
    required this.vaultConfig,
  });

  final Directory dir;
  final String stagingDir;
  final String fileName;
  final BackupManifest manifest;
  final BackupLibrary library;
  final Map<String, String>? settings;
  final VaultConfig? vaultConfig;

  ManifestEntry entry(String path) =>
      manifest.entries.firstWhere((e) => e.path == path);

  File staged(String path) => File(BackupArchiver.stagedPath(stagingDir, path));
}

class BackupRepositoryImpl implements BackupRepository {
  BackupRepositoryImpl({
    required this._db,
    required this._storage,
    required this._archiver,
    required this._destination,
    required this._picker,
    required this._disk,
    required this._preferences,
    required this._errors,
    required this._logger,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final AppDatabase _db;
  final AppStorageService _storage;
  final BackupArchiver _archiver;
  final BackupDestination _destination;
  final FilePickerService _picker;
  final DiskSpace _disk;
  final PreferencesStore _preferences;
  final ErrorMapper _errors;
  final AppLogger _logger;
  final DateTime Function() _now;

  /// Room left over on top of the files themselves.
  static const int _spareBytes = 32 * 1024 * 1024;
  static final Random _random = Random.secure();

  _Pending? _pending;

  File get _vaultConfigFile => File(
    p.join(
      _storage.folder(StorageFolder.vault).path,
      VaultSecurityRepositoryImpl.fileName,
    ),
  );

  // ------------------------------------------------------------- history

  @override
  Stream<List<BackupHistoryEntry>> watchHistory() =>
      (_db.select(_db.backupHistory)
            ..orderBy([
              (h) => OrderingTerm.desc(h.createdAt),
              (h) => OrderingTerm.desc(h.id),
            ])
            ..limit(20))
          .watch()
          .map(
            (rows) => [
              for (final r in rows)
                BackupHistoryEntry(
                  id: r.id,
                  kind: r.kind,
                  status: r.status,
                  fileName: r.fileName,
                  sizeBytes: r.sizeBytes,
                  documentCount: r.documentCount,
                  createdAt: r.createdAt,
                ),
            ],
          );

  Future<void> _record(
    BackupKind kind,
    BackupStatus status,
    String fileName, {
    int? sizeBytes,
    int? documentCount,
  }) async {
    try {
      await _db
          .into(_db.backupHistory)
          .insert(
            BackupHistoryCompanion.insert(
              kind: kind,
              status: status,
              fileName: fileName,
              sizeBytes: Value(sizeBytes),
              documentCount: Value(documentCount),
              formatVersion: BackupFormat.version,
              createdAt: _now(),
            ),
          );
    } on Object catch (error) {
      _logger.warning('Backup history not recorded', error: error);
    }
  }

  // -------------------------------------------------------------- backup

  @override
  Future<Result<BackupOutcome>> createBackup({
    CancelToken? cancelToken,
    void Function(BackupProgress progress)? onProgress,
  }) => _errors.guard('createBackup', () async {
    final now = _now();
    final fileName = backupFileName(now);
    await discardPending();
    await _clearStaleWork();
    final work = await _workDir('backup');
    try {
      onProgress?.call(const BackupProgress(BackupStage.preparing));
      final collected = await _collect(work);
      cancelToken?.throwIfCancelled();
      final needed =
          collected.items.fold<int>(
            0,
            (sum, i) => sum + File(i.sourcePath).lengthSync(),
          ) +
          _spareBytes;
      await _requireSpace(needed);

      final zip = File(p.join(work.path, fileName));
      final manifest = await _archiver.pack(
        PackJob(
          outputPath: zip.path,
          items: collected.items,
          createdAt: now,
          documentCount: collected.documentCount,
          folderCount: collected.folderCount,
          vaultFileCount: collected.vaultFileCount,
        ),
        cancelToken: cancelToken,
        onProgress: (done, total) => onProgress?.call(
          BackupProgress(BackupStage.packing, done: done, total: total),
        ),
      );
      cancelToken?.throwIfCancelled();
      onProgress?.call(const BackupProgress(BackupStage.saving));
      final size = await zip.length();
      final saved = await _destination.save(zip);
      if (!saved) {
        await _record(BackupKind.backup, BackupStatus.cancelled, fileName);
        return const BackupNotSaved();
      }
      await _record(
        BackupKind.backup,
        BackupStatus.success,
        fileName,
        sizeBytes: size,
        documentCount: manifest.documentCount,
      );
      return BackupSaved(
        fileName: fileName,
        sizeBytes: size,
        documentCount: manifest.documentCount,
        vaultFileCount: manifest.vaultFileCount,
        missingFiles: collected.missingFiles,
      );
    } on OperationCancelledException {
      await _record(BackupKind.backup, BackupStatus.cancelled, fileName);
      rethrow;
    } on Object {
      await _record(BackupKind.backup, BackupStatus.failed, fileName);
      rethrow;
    } finally {
      await _deleteQuietly(work);
    }
  });

  /// `DocuSmart-backup-2026-12-13-1530.zip`
  static String backupFileName(DateTime at) {
    String two(int v) => v.toString().padLeft(2, '0');
    return 'DocuSmart-backup-${at.year}-${two(at.month)}-${two(at.day)}-'
        '${two(at.hour)}${two(at.minute)}.zip';
  }

  Future<
    ({
      List<PackItem> items,
      int documentCount,
      int folderCount,
      int vaultFileCount,
      int missingFiles,
    })
  >
  _collect(Directory work) async {
    // The recycle bin is not backed up.
    final folderRows = await (_db.select(
      _db.folders,
    )..where((f) => f.isDeleted.equals(false))).get();
    final folderIds = {for (final f in folderRows) f.id};
    final docRows = await (_db.select(
      _db.documents,
    )..where((d) => d.isDeleted.equals(false))).get();

    final items = <PackItem>[];
    final documents = <BackupDocument>[];
    var missing = 0;
    for (final d in docRows) {
      final file = _storage.resolve(d.relativePath);
      if (!await file.exists()) {
        missing++;
        continue;
      }
      final stored = p.basename(d.relativePath);
      final entry = BackupFormat.isAllowedPath(BackupFormat.fileEntry(stored))
          ? BackupFormat.fileEntry(stored)
          : BackupFormat.fileEntry('document-${d.id}');
      items.add(PackItem(sourcePath: file.path, entry: entry));
      documents.add(
        BackupDocument(
          id: d.id,
          name: d.name,
          folderId: folderIds.contains(d.folderId) ? d.folderId : null,
          entry: entry,
          mimeType: d.mimeType,
          extension: d.extension,
          fileType: d.fileType,
          source: d.source,
          sizeBytes: d.sizeBytes,
          checksum: d.checksum,
          pageCount: d.pageCount,
          lastPage: d.lastPage,
          openCount: d.openCount,
          isFavorite: d.isFavorite,
          lastAccessedAt: d.lastAccessedAt,
          createdAt: d.createdAt,
          updatedAt: d.updatedAt,
        ),
      );
    }
    final docIds = {for (final d in documents) d.id};
    bool included(int documentId) => docIds.contains(documentId);

    final bookmarks = [
      for (final b in await _db.select(_db.bookmarks).get())
        if (included(b.documentId))
          BackupBookmark(
            documentId: b.documentId,
            pageNo: b.pageNo,
            label: b.label,
            createdAt: b.createdAt,
          ),
    ];
    final history = [
      for (final h in await _db.select(_db.documentHistory).get())
        if (included(h.documentId))
          BackupHistoryItem(
            documentId: h.documentId,
            action: h.action,
            occurredAt: h.occurredAt,
          ),
    ];
    final ocrPages = [
      for (final o in await _db.select(_db.ocrPages).get())
        if (included(o.documentId))
          BackupOcrPage(
            documentId: o.documentId,
            pageNo: o.pageNo,
            text: o.body,
            language: o.language,
            createdAt: o.createdAt,
            updatedAt: o.updatedAt,
          ),
    ];

    // The vault is copied encrypted, exactly as stored.
    final vaultItems = <BackupVaultItem>[];
    final config = _vaultConfigFile;
    if (await config.exists()) {
      items.add(
        PackItem(
          sourcePath: config.path,
          entry: BackupFormat.vaultConfigPath,
          compress: true,
        ),
      );
      for (final v in await _db.select(_db.vaultDocuments).get()) {
        final file = _storage.resolve(
          _storage.relativePathFor(StorageFolder.vault, v.storedFileName),
        );
        final item = BackupVaultItem(
          storedFileName: v.storedFileName,
          encryptedMetadata: v.encryptedMetadata,
          encryptedSizeBytes: v.encryptedSizeBytes,
          createdAt: v.createdAt,
        );
        if (!BackupFormat.isAllowedPath(item.entry) || !await file.exists()) {
          missing++;
          continue;
        }
        items.add(PackItem(sourcePath: file.path, entry: item.entry));
        vaultItems.add(item);
      }
    }

    final library = BackupLibrary(
      folders: [
        for (final f in folderRows)
          BackupFolder(
            id: f.id,
            name: f.name,
            parentId: folderIds.contains(f.parentId) ? f.parentId : null,
            createdAt: f.createdAt,
            updatedAt: f.updatedAt,
          ),
      ],
      documents: documents,
      bookmarks: bookmarks,
      history: history,
      ocrPages: ocrPages,
      vaultItems: vaultItems,
    );
    final libraryFile = File(p.join(work.path, 'library.json'));
    await libraryFile.writeAsString(library.encode(), flush: true);

    final settings = <String, String>{
      for (final key in PreferenceKeys.all) key: ?_preferences.getString(key),
    };
    final settingsFile = File(p.join(work.path, 'settings.json'));
    await settingsFile.writeAsString(
      BackupSettings.encode(settings),
      flush: true,
    );

    return (
      items: [
        PackItem(
          sourcePath: libraryFile.path,
          entry: BackupFormat.libraryPath,
          compress: true,
        ),
        PackItem(
          sourcePath: settingsFile.path,
          entry: BackupFormat.settingsPath,
          compress: true,
        ),
        ...items,
      ],
      documentCount: documents.length,
      folderCount: folderRows.length,
      vaultFileCount: vaultItems.length,
      missingFiles: missing,
    );
  }

  // ---------------------------------------------------------- check backup

  @override
  Future<Result<BackupPreview?>> pickAndCheck({
    CancelToken? cancelToken,
    void Function(BackupProgress progress)? onProgress,
  }) => _errors.guard('backupPickAndCheck', () async {
    await discardPending();
    await _clearStaleWork();
    final source = await _picker.pickBackupFile();
    if (source == null) return null;
    final dir = await _workDir('restore');
    try {
      onProgress?.call(const BackupProgress(BackupStage.reading));
      final zip = File(p.join(dir.path, 'backup.zip'));
      try {
        final sink = zip.openWrite();
        var read = 0;
        try {
          await for (final chunk in source.openRead()) {
            cancelToken?.throwIfCancelled();
            sink.add(chunk);
            read += chunk.length;
            onProgress?.call(BackupProgress(BackupStage.reading, done: read));
          }
        } finally {
          await sink.close();
        }
      } finally {
        await _clearPicker();
      }

      final manifest = await _archiver.readManifest(zip.path);
      await _requireSpace(manifest.totalBytes + _spareBytes);
      final staging = p.join(dir.path, 'staged');
      await _archiver.extractAndVerify(
        zip.path,
        staging,
        cancelToken: cancelToken,
        onProgress: (done, total) => onProgress?.call(
          BackupProgress(BackupStage.verifying, done: done, total: total),
        ),
      );
      // Everything is extracted and checked; the archive is not needed.
      await _deleteQuietly(zip);

      final pending = await _load(dir, staging, source.name, manifest);
      final existing = await _existingChecksums();
      final duplicates = pending.library.documents
          .where((d) => existing.contains(pending.entry(d.entry).sha256))
          .length;
      _pending = pending;
      return BackupPreview(
        fileName: source.name,
        createdAt: manifest.createdAt,
        documentCount: pending.library.documents.length,
        folderCount: pending.library.folders.length,
        ocrPageCount: pending.library.ocrPages.length,
        vaultFileCount: pending.library.vaultItems.length,
        totalBytes: manifest.totalBytes,
        hasSettings: pending.settings?.isNotEmpty ?? false,
        vaultMode: await _vaultModeFor(pending),
        alreadyInLibrary: duplicates,
      );
    } on Object {
      await _deleteQuietly(dir);
      rethrow;
    }
  });

  Future<_Pending> _load(
    Directory dir,
    String staging,
    String fileName,
    BackupManifest manifest,
  ) async {
    final listed = {for (final e in manifest.entries) e.path};
    File staged(String path) => File(BackupArchiver.stagedPath(staging, path));

    final library = BackupLibrary.decode(
      await staged(BackupFormat.libraryPath).readAsString(),
    );
    // Every file the library refers to must be in the (checked) archive.
    final referenced = [
      for (final d in library.documents) d.entry,
      for (final v in library.vaultItems) v.entry,
    ];
    final hasVaultConfig = listed.contains(BackupFormat.vaultConfigPath);
    if (!referenced.every(listed.contains) ||
        referenced.toSet().length != referenced.length ||
        (library.vaultItems.isNotEmpty && !hasVaultConfig)) {
      throw const BackupFormatException(BackupProblem.damaged);
    }

    Map<String, String>? settings;
    if (listed.contains(BackupFormat.settingsPath)) {
      settings = BackupSettings.decode(
        await staged(BackupFormat.settingsPath).readAsString(),
        PreferenceKeys.all,
      );
    }

    VaultConfig? vaultConfig;
    if (hasVaultConfig) {
      try {
        final json = jsonDecode(
          await staged(BackupFormat.vaultConfigPath).readAsString(),
        );
        vaultConfig = VaultConfig.fromJson((json as Map).cast());
      } on Object {
        throw const BackupFormatException(BackupProblem.damaged);
      }
    }
    return _Pending(
      dir: dir,
      stagingDir: staging,
      fileName: fileName,
      manifest: manifest,
      library: library,
      settings: settings,
      vaultConfig: vaultConfig,
    );
  }

  Future<VaultRestoreMode> _vaultModeFor(_Pending pending) async {
    final incoming = pending.vaultConfig;
    if (incoming == null || pending.library.vaultItems.isEmpty) {
      return VaultRestoreMode.none;
    }
    final VaultConfig? current;
    try {
      current = await VaultConfigStore(() => _vaultConfigFile).read();
    } on FormatException {
      return VaultRestoreMode.differentVault;
    }
    if (current == null) return VaultRestoreMode.restoreVault;
    // keyCheck is fixed when a vault is created, so equal values mean the
    // same vault (same data key).
    return _sameBytes(current.keyCheck, incoming.keyCheck)
        ? VaultRestoreMode.addToVault
        : VaultRestoreMode.differentVault;
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<Set<String>> _existingChecksums() async {
    final rows =
        await (_db.selectOnly(_db.documents)
              ..addColumns([_db.documents.checksum])
              ..where(_db.documents.isDeleted.equals(false)))
            .get();
    return {for (final r in rows) ?r.read(_db.documents.checksum)};
  }

  // ------------------------------------------------------------- restore

  @override
  Future<Result<RestoreResult>> restore({
    required bool restoreSettings,
    void Function(BackupProgress progress)? onProgress,
  }) => _errors.guard('backupRestore', () async {
    final pending = _pending;
    if (pending == null) {
      throw const InvalidInputException('Choose a backup to restore first.');
    }
    final moved = <File>[];
    var configWritten = false;
    try {
      final library = pending.library;
      final existing = await _existingChecksums();
      final vaultMode = await _vaultModeFor(pending);
      final restoreVault =
          vaultMode == VaultRestoreMode.restoreVault ||
          vaultMode == VaultRestoreMode.addToVault;
      final total =
          library.documents.length +
          (restoreVault ? library.vaultItems.length : 0);
      var done = 0;
      void step() => onProgress?.call(
        BackupProgress(BackupStage.restoring, done: ++done, total: total),
      );
      onProgress?.call(BackupProgress(BackupStage.restoring, total: total));

      // 1. Files into place, under new names, so nothing is overwritten.
      final newPaths = <int, String>{};
      var skipped = 0;
      for (final d in library.documents) {
        final entry = pending.entry(d.entry);
        if (existing.contains(entry.sha256)) {
          skipped++;
          step();
          continue;
        }
        existing.add(entry.sha256);
        final relative = _storage.relativePathFor(
          _folderFor(d.source),
          _storage.newStorageFileName(
            FileNameUtils.extensionOf(d.name).isEmpty
                ? d.extension
                : FileNameUtils.extensionOf(d.name),
          ),
        );
        final target = _storage.resolve(relative);
        await _move(pending.staged(d.entry), target);
        moved.add(target);
        newPaths[d.id] = relative;
        step();
      }

      final vaultRows = <BackupVaultItem>[];
      if (restoreVault) {
        final present = {
          for (final v in await _db.select(_db.vaultDocuments).get())
            v.storedFileName,
        };
        for (final v in library.vaultItems) {
          final target = _storage.resolve(
            _storage.relativePathFor(StorageFolder.vault, v.storedFileName),
          );
          if (present.contains(v.storedFileName) || await target.exists()) {
            step();
            continue;
          }
          await _move(pending.staged(v.entry), target);
          moved.add(target);
          vaultRows.add(v);
          step();
        }
        if (vaultMode == VaultRestoreMode.restoreVault) {
          // Opened with the backup's PIN or recovery key. Biometric unlock
          // must be set up again on this device; old attempts are cleared.
          final store = VaultConfigStore(() => _vaultConfigFile);
          if (await store.read() != null) {
            throw const FailureException(
              BackupFailure('A vault was set up meanwhile. Try again.'),
            );
          }
          await store.write(
            pending.vaultConfig!.copyWith(
              failedAttempts: 0,
              lockedUntil: () => null,
              biometricsEnabled: false,
            ),
          );
          configWritten = true;
        }
      }

      // 2. All records in one transaction.
      final foldersCreated = await _db.transaction(() async {
        final folderMap = <int, int?>{};
        var created = 0;
        for (final f in library.foldersParentsFirst()) {
          final parentId = f.parentId == null ? null : folderMap[f.parentId];
          final name = FileNameUtils.sanitize(f.name);
          final same = await _folderNamed(name, parentId);
          if (same != null) {
            folderMap[f.id] = same;
            continue;
          }
          folderMap[f.id] = await _db
              .into(_db.folders)
              .insert(
                FoldersCompanion.insert(
                  name: name,
                  parentId: Value(parentId),
                  createdAt: f.createdAt,
                  updatedAt: f.updatedAt,
                ),
              );
          created++;
        }

        final docMap = <int, int>{};
        for (final d in library.documents) {
          final relative = newPaths[d.id];
          if (relative == null) continue;
          final entry = pending.entry(d.entry);
          final folderId = d.folderId == null ? null : folderMap[d.folderId];
          final name = await FileNameUtils.uniqueName(
            FileNameUtils.sanitize(d.name),
            (candidate) => _documentNameTaken(candidate, folderId),
          );
          docMap[d.id] = await _db
              .into(_db.documents)
              .insert(
                DocumentsCompanion.insert(
                  name: name,
                  relativePath: relative,
                  folderId: Value(folderId),
                  mimeType: d.mimeType,
                  extension: d.extension,
                  fileType: d.fileType,
                  source: d.source,
                  sizeBytes: entry.size,
                  checksum: entry.sha256,
                  pageCount: Value(d.pageCount),
                  lastPage: Value(d.lastPage),
                  openCount: Value(d.openCount),
                  isFavorite: Value(d.isFavorite),
                  lastAccessedAt: Value(d.lastAccessedAt),
                  createdAt: d.createdAt,
                  updatedAt: d.updatedAt,
                ),
              );
        }
        for (final b in library.bookmarks) {
          final id = docMap[b.documentId];
          if (id == null) continue;
          await _db
              .into(_db.bookmarks)
              .insert(
                BookmarksCompanion.insert(
                  documentId: id,
                  pageNo: b.pageNo,
                  label: Value(b.label),
                  createdAt: b.createdAt,
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }
        for (final h in library.history) {
          final id = docMap[h.documentId];
          if (id == null) continue;
          await _db
              .into(_db.documentHistory)
              .insert(
                DocumentHistoryCompanion.insert(
                  documentId: id,
                  action: h.action,
                  occurredAt: h.occurredAt,
                ),
              );
        }
        // OCR text reaches the search index through database triggers.
        for (final o in library.ocrPages) {
          final id = docMap[o.documentId];
          if (id == null) continue;
          await _db
              .into(_db.ocrPages)
              .insert(
                OcrPagesCompanion.insert(
                  documentId: id,
                  pageNo: o.pageNo,
                  body: o.text,
                  language: o.language,
                  createdAt: o.createdAt,
                  updatedAt: o.updatedAt,
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }
        for (final v in vaultRows) {
          await _db
              .into(_db.vaultDocuments)
              .insert(
                VaultDocumentsCompanion.insert(
                  storedFileName: v.storedFileName,
                  encryptedMetadata: Uint8List.fromList(v.encryptedMetadata),
                  encryptedSizeBytes: v.encryptedSizeBytes,
                  createdAt: v.createdAt,
                ),
              );
        }
        return created;
      });

      var settingsRestored = false;
      final settings = pending.settings;
      if (restoreSettings && settings != null && settings.isNotEmpty) {
        for (final MapEntry(:key, :value) in settings.entries) {
          await _preferences.setString(key, value);
        }
        settingsRestored = true;
      }

      final result = RestoreResult(
        documentsRestored: newPaths.length,
        documentsSkipped: skipped,
        foldersCreated: foldersCreated,
        vaultFilesRestored: vaultRows.length,
        vaultSkipped: vaultMode == VaultRestoreMode.differentVault
            ? library.vaultItems.length
            : 0,
        settingsRestored: settingsRestored,
      );
      await _record(
        BackupKind.restore,
        BackupStatus.success,
        pending.fileName,
        sizeBytes: pending.manifest.totalBytes,
        documentCount: result.documentsRestored,
      );
      return result;
    } on Object {
      // Undo: remove every file put in place, so a failed restore leaves
      // the library as it was.
      for (final file in moved) {
        await _deleteQuietly(file);
      }
      if (configWritten) await _deleteQuietly(_vaultConfigFile);
      await _record(BackupKind.restore, BackupStatus.failed, pending.fileName);
      rethrow;
    } finally {
      await discardPending();
    }
  });

  @override
  Future<void> discardPending() async {
    final pending = _pending;
    _pending = null;
    if (pending != null) await _deleteQuietly(pending.dir);
  }

  // ------------------------------------------------------------- helpers

  static StorageFolder _folderFor(DocumentSource source) => switch (source) {
    DocumentSource.scanned => StorageFolder.scanned,
    DocumentSource.converted => StorageFolder.converted,
    DocumentSource.exported => StorageFolder.exports,
    _ => StorageFolder.documents,
  };

  Expression<bool> _inFolder(GeneratedColumn<int> column, int? folderId) =>
      folderId == null ? column.isNull() : column.equals(folderId);

  Future<int?> _folderNamed(String name, int? parentId) async {
    final row =
        await (_db.select(_db.folders)
              ..where(
                (f) =>
                    f.isDeleted.equals(false) &
                    _inFolder(f.parentId, parentId) &
                    f.name.collate(Collate.noCase).equals(name),
              )
              ..limit(1))
            .getSingleOrNull();
    return row?.id;
  }

  Future<bool> _documentNameTaken(String name, int? folderId) async {
    final row =
        await (_db.select(_db.documents)
              ..where(
                (d) =>
                    d.isDeleted.equals(false) &
                    _inFolder(d.folderId, folderId) &
                    d.name.collate(Collate.noCase).equals(name),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<void> _requireSpace(int bytes) async {
    final free = await _disk.freeBytes();
    if (free != null && free < bytes) {
      throw const FailureException(
        LowStorageFailure(
          'Not enough free space on this device. Free up some space and '
          'try again.',
        ),
      );
    }
  }

  /// Removes work folders left behind if the app was closed mid-job.
  Future<void> _clearStaleWork() async {
    final dir = _storage.folder(StorageFolder.backups);
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      await _deleteQuietly(entity);
    }
  }

  Future<Directory> _workDir(String prefix) async {
    final suffix = List.generate(
      8,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final dir = Directory(
      p.join(_storage.folder(StorageFolder.backups).path, '$prefix-$suffix'),
    );
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> _move(File source, File destination) async {
    await destination.parent.create(recursive: true);
    try {
      await source.rename(destination.path);
    } on FileSystemException {
      await source.copy(destination.path);
      await _deleteQuietly(source);
    }
  }

  Future<void> _clearPicker() async {
    try {
      await _picker.clearTemporaryFiles();
    } on Object catch (error) {
      _logger.warning('Picker cache was not cleared', error: error);
    }
  }

  Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } on FileSystemException catch (error) {
      _logger.warning('Could not delete a backup file', error: error);
    }
  }
}
