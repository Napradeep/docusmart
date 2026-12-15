import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/security/vault_crypto.dart';
import '../../../core/security/vault_session.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_storage_service.dart';
import '../../../core/utils/cancel_token.dart';
import '../../../core/utils/file_name_utils.dart';
import '../../../core/utils/file_type_detector.dart';
import '../../../shared/models/document_enums.dart';
import '../../files/data/file_picker_service.dart';
import '../../files/domain/file_models.dart';
import '../../files/domain/file_repository.dart';
import '../domain/vault_models.dart';
import '../domain/vault_repository.dart';

class VaultItemsRepositoryImpl implements VaultItemsRepository {
  VaultItemsRepositoryImpl({
    required this._db,
    required this._storage,
    required this._crypto,
    required this._session,
    required this._files,
    required this._picker,
    required this._errors,
    required this._logger,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final AppDatabase _db;
  final AppStorageService _storage;
  final VaultCrypto _crypto;
  final VaultSession _session;
  final FileRepository _files;
  final FilePickerService _picker;
  final ErrorMapper _errors;
  final AppLogger _logger;
  final DateTime Function() _now;

  /// A private copy of the key for one operation, so a lock (which wipes
  /// the session key) can never make an operation use a zeroed key.
  Uint8List _keyCopy() => Uint8List.fromList(_session.key);

  @override
  Future<Result<List<VaultItem>>> items() =>
      _errors.guard('vaultItems', () async {
        final key = _keyCopy();
        try {
          final rows = await _db.select(_db.vaultDocuments).get();
          final items = <VaultItem>[];
          for (final row in rows) {
            try {
              items.add(await _decodeItem(row, key));
            } on Object catch (error) {
              _logger.warning('A vault item could not be read', error: error);
            }
          }
          items.sort((a, b) => b.addedAt.compareTo(a.addedAt));
          return items;
        } finally {
          wipe(key);
        }
      });

  Future<VaultItem> _decodeItem(VaultDocumentRow row, List<int> key) async {
    final clear = await _crypto.decryptMetadata(row.encryptedMetadata, key);
    final json = (jsonDecode(utf8.decode(clear)) as Map)
        .cast<String, Object?>();
    return VaultItem(
      id: row.id,
      name: json['name']! as String,
      extension: json['ext']! as String,
      mimeType: json['mime']! as String,
      fileType:
          DocumentFileType.values.asNameMap()[json['type']] ??
          DocumentFileType.other,
      sizeBytes: json['size']! as int,
      addedAt: DateTime.parse(json['added']! as String).toLocal(),
    );
  }

  @override
  Future<Result<VaultImportResult>> add(
    List<ImportSource> sources, {
    CancelToken? cancelToken,
    void Function(VaultProgress progress)? onProgress,
  }) => _errors.guard(
    'vaultAdd',
    () => _session.keepUnlockedDuring(
      () => _add(sources, cancelToken: cancelToken, onProgress: onProgress),
    ),
  );

  Future<VaultImportResult> _add(
    List<ImportSource> sources, {
    CancelToken? cancelToken,
    void Function(VaultProgress progress)? onProgress,
  }) async {
    final key = _keyCopy();
    var added = 0;
    var failed = 0;
    try {
      onProgress?.call(VaultProgress(0, sources.length));
      for (final (i, source) in sources.indexed) {
        cancelToken?.throwIfCancelled();
        try {
          await _addOne(source, key, cancelToken);
          added++;
        } on OperationCancelledException {
          rethrow;
        } on Object catch (error) {
          failed++;
          _logger.warning('A file was not added to the vault', error: error);
        }
        onProgress?.call(VaultProgress(i + 1, sources.length));
      }
      return VaultImportResult(added: added, failed: failed);
    } finally {
      wipe(key);
    }
  }

  Future<int> _addOne(
    ImportSource source,
    List<int> key,
    CancelToken? cancelToken,
  ) async {
    var name = FileNameUtils.sanitize(source.name);
    if (name.isEmpty) name = 'File';
    final extension = FileNameUtils.extensionOf(name);
    final storedName = _storage.newStorageFileName('dsv');
    final target = _storage.resolve(
      _storage.relativePathFor(StorageFolder.vault, storedName),
    );
    // Keep the first bytes to recognise the type when the name has none.
    final header = <int>[];
    final input = source.openRead().map((chunk) {
      if (header.length < 64) {
        header.addAll(chunk.take(64 - header.length));
      }
      return chunk;
    });
    try {
      final size = await _crypto.encryptStream(
        input,
        target,
        key,
        cancelToken: cancelToken,
      );
      final type = FileTypeDetector.detect(extension, header);
      final metadata = utf8.encode(
        jsonEncode({
          'name': name,
          'ext': extension,
          'mime': type.mimeType,
          'type': type.fileType.name,
          'size': size,
          'added': _now().toUtc().toIso8601String(),
        }),
      );
      return await _db
          .into(_db.vaultDocuments)
          .insert(
            VaultDocumentsCompanion.insert(
              storedFileName: storedName,
              encryptedMetadata: await _crypto.encryptMetadata(metadata, key),
              encryptedSizeBytes: await target.length(),
              createdAt: _now(),
            ),
          );
    } on Object {
      await _deleteQuietly(target);
      rethrow;
    }
  }

  @override
  Future<Result<VaultImportResult?>> pickAndAdd({
    CancelToken? cancelToken,
    void Function(VaultProgress progress)? onProgress,
  }) => _errors.guard(
    'vaultPickAndAdd',
    () => _session.keepUnlockedDuring(() async {
      try {
        final sources = await _picker.pickFiles();
        if (sources.isEmpty) return null;
        return await _add(
          sources,
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
      } finally {
        // The picker's clear copies are deleted right away.
        try {
          await _picker.clearTemporaryFiles();
        } on Object catch (error) {
          _logger.warning('Picker cache was not cleared', error: error);
        }
      }
    }),
  );

  @override
  Future<Result<VaultImportResult>> moveFromLibrary(Set<int> documentIds) =>
      _errors.guard(
        'vaultMoveFromLibrary',
        () => _session.keepUnlockedDuring(() async {
          final key = _keyCopy();
          var added = 0;
          var failed = 0;
          try {
            for (final id in documentIds) {
              final row = await (_db.select(
                _db.documents,
              )..where((d) => d.id.equals(id))).getSingleOrNull();
              if (row == null || row.isDeleted) {
                failed++;
                continue;
              }
              final file = _storage.resolve(row.relativePath);
              if (!await file.exists()) {
                failed++;
                continue;
              }
              try {
                await _addOne(
                  ImportSource(name: row.name, openRead: file.openRead),
                  key,
                  null,
                );
              } on Object catch (error) {
                failed++;
                _logger.warning('A document was not moved', error: error);
                continue;
              }
              // Only after the encrypted copy is safely stored. Permanent
              // deletion works on recycled items, so recycle first.
              _unwrap(await _files.moveToRecycleBin(documentIds: {id}));
              _unwrap(await _files.deletePermanently(documentIds: {id}));
              added++;
            }
            return VaultImportResult(added: added, failed: failed);
          } finally {
            wipe(key);
          }
        }),
      );

  Future<(VaultDocumentRow, VaultItem, File)> _require(
    int id,
    List<int> key,
  ) async {
    final row = await (_db.select(
      _db.vaultDocuments,
    )..where((v) => v.id.equals(id))).getSingleOrNull();
    if (row == null) throw const ItemNotFoundException();
    final file = _storage.resolve(
      _storage.relativePathFor(StorageFolder.vault, row.storedFileName),
    );
    if (!await file.exists()) throw const MissingFileException();
    return (row, await _decodeItem(row, key), file);
  }

  @override
  Future<Result<OpenedVaultItem>> open(int id) =>
      _errors.guard('vaultOpen', () async {
        final key = _keyCopy();
        try {
          final (_, item, file) = await _require(id, key);
          return OpenedVaultItem(
            item: item,
            bytes: await _crypto.decryptToBytes(file, key),
          );
        } finally {
          wipe(key);
        }
      });

  @override
  Future<Result<File>> prepareShare(int id) =>
      _errors.guard('vaultPrepareShare', () async {
        final key = _keyCopy();
        try {
          final (_, item, file) = await _require(id, key);
          final dir = await _storage.createTempSubdir('vault-share');
          final out = File(p.join(dir.path, item.name));
          try {
            await _crypto.decryptToFile(file, out, key);
          } on Object {
            await _deleteQuietly(dir);
            rethrow;
          }
          return out;
        } finally {
          wipe(key);
        }
      });

  @override
  Future<void> discardShared(File file) async {
    final dir = file.parent;
    await _deleteQuietly(file);
    if (p.isWithin(_storage.tempDir.path, dir.path)) {
      await _deleteQuietly(dir);
    }
  }

  @override
  Future<Result<void>> share(
    int id,
    Future<void> Function(File file, String mimeType) present,
  ) => _errors.guard(
    'vaultShare',
    () => _session.keepUnlockedDuring(() async {
      final mimeType = await _mimeTypeOf(id);
      final file = switch (await prepareShare(id)) {
        Ok(:final value) => value,
        Err(:final failure) => throw FailureException(failure),
      };
      try {
        await present(file, mimeType);
      } finally {
        await discardShared(file);
      }
    }),
  );

  Future<String> _mimeTypeOf(int id) async {
    final key = _keyCopy();
    try {
      final (_, item, _) = await _require(id, key);
      return item.mimeType;
    } finally {
      wipe(key);
    }
  }

  @override
  Future<Result<int>> moveToLibrary(int id) =>
      _errors.guard('vaultMoveToLibrary', () async {
        final shared = await prepareShare(id);
        final clear = switch (shared) {
          Ok(:final value) => value,
          Err(:final failure) => throw FailureException(failure),
        };
        try {
          final staged = _unwrap(
            await _files.stageImport([
              ImportSource(
                name: p.basename(clear.path),
                openRead: clear.openRead,
              ),
            ]),
          );
          final result = _unwrap(
            await _files.commitImport(
              staged.items,
              includeDuplicates: true,
              previouslyFailed: staged.failed,
            ),
          );
          if (result.documentIds.isEmpty) {
            throw const FailureException(
              VaultFailure('The file could not be moved to your library.'),
            );
          }
          await _deleteItem(id);
          return result.documentIds.single;
        } finally {
          await discardShared(clear);
        }
      });

  @override
  Future<Result<void>> delete(int id) => _errors.guard('vaultDelete', () async {
    // Deleting needs the vault open, like every other action.
    _session.key;
    await _deleteItem(id);
  });

  Future<void> _deleteItem(int id) async {
    final row = await (_db.select(
      _db.vaultDocuments,
    )..where((v) => v.id.equals(id))).getSingleOrNull();
    if (row == null) throw const ItemNotFoundException();
    await (_db.delete(_db.vaultDocuments)..where((v) => v.id.equals(id))).go();
    await _deleteQuietly(
      _storage.resolve(
        _storage.relativePathFor(StorageFolder.vault, row.storedFileName),
      ),
    );
  }

  T _unwrap<T>(Result<T> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw FailureException(failure),
  };

  Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } on FileSystemException catch (error) {
      _logger.warning('A vault temporary file was not deleted', error: error);
    }
  }
}
