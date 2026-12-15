import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../../core/errors/app_exception.dart';
import '../../../core/utils/cancel_token.dart';
import 'backup_format.dart';

/// A file to put in the archive.
final class PackItem {
  const PackItem({
    required this.sourcePath,
    required this.entry,
    this.compress = false,
  });

  final String sourcePath;
  final String entry;

  /// Deflate (for JSON). Documents are stored as-is: most are already
  /// compressed, and storing is much faster.
  final bool compress;
}

final class PackJob {
  const PackJob({
    required this.outputPath,
    required this.items,
    required this.createdAt,
    required this.documentCount,
    required this.folderCount,
    required this.vaultFileCount,
  });

  final String outputPath;
  final List<PackItem> items;
  final DateTime createdAt;
  final int documentCount;
  final int folderCount;
  final int vaultFileCount;
}

/// Builds and reads backup archives in a background isolate, so the UI
/// stays smooth, with progress and a hard cancel (the isolate is killed).
class BackupArchiver {
  const BackupArchiver();

  /// Writes the archive and returns its manifest. [onProgress] gets bytes
  /// done and total.
  Future<BackupManifest> pack(
    PackJob job, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
  }) async {
    final json = await _run(
      _packEntry,
      job,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    return BackupManifest.fromJson(jsonDecode(json as String));
  }

  /// Reads and checks only the manifest (fast).
  Future<BackupManifest> readManifest(String zipPath) async {
    final json = await _run(_manifestEntry, zipPath);
    return BackupManifest.fromJson(jsonDecode(json as String));
  }

  /// Extracts every entry listed in the manifest into [stagingDir] and
  /// checks its size and SHA-256. Throws [BackupFormatException] on any
  /// mismatch. Entries not in the manifest are ignored.
  Future<void> extractAndVerify(
    String zipPath,
    String stagingDir, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
  }) => _run(
    _extractEntry,
    [zipPath, stagingDir],
    cancelToken: cancelToken,
    onProgress: onProgress,
  );

  /// Where [entry] is placed by [extractAndVerify].
  static String stagedPath(String stagingDir, String entry) =>
      p.joinAll([stagingDir, ...entry.split('/')]);

  Future<Object?> _run(
    void Function(List<Object?>) entry,
    Object payload, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
  }) async {
    cancelToken?.throwIfCancelled();
    final port = ReceivePort();
    final completer = Completer<Object?>();
    Timer? watch;
    Isolate? isolate;
    final sub = port.listen((message) {
      if (completer.isCompleted) return;
      switch (message) {
        case ['p', final int done, final int total]:
          onProgress?.call(done, total);
        case ['ok', final Object? result]:
          completer.complete(result);
        case ['err', final String kind, final int code]:
          completer.completeError(_errorFrom(kind, code));
        case [_, _]:
          // Uncaught error inside the isolate (details withheld: they may
          // contain paths).
          completer.completeError(StateError('Backup worker failed'));
        case null:
          completer.completeError(StateError('Backup worker stopped'));
      }
    });
    try {
      isolate = await Isolate.spawn(
        entry,
        [port.sendPort, payload],
        onError: port.sendPort,
        onExit: port.sendPort,
        errorsAreFatal: true,
      );
      if (cancelToken != null) {
        watch = Timer.periodic(const Duration(milliseconds: 100), (_) {
          if (cancelToken.isCancelled && !completer.isCompleted) {
            isolate?.kill(priority: Isolate.immediate);
            completer.completeError(const OperationCancelledException());
          }
        });
      }
      return await completer.future;
    } finally {
      watch?.cancel();
      await sub.cancel();
      port.close();
    }
  }

  static Object _errorFrom(String kind, int code) => switch (kind) {
    'format' => BackupFormatException(BackupProblem.values[code]),
    'fs' => FileSystemException('', '', OSError('', code)),
    _ => StateError('Backup worker failed'),
  };
}

// ------------------------------------------------------------ isolates

void _guarded(List<Object?> args, Object? Function(Object payload) work) {
  final port = args[0]! as SendPort;
  try {
    port.send(['ok', work(args[1]!)]);
  } on BackupFormatException catch (e) {
    port.send(['err', 'format', e.problem.index]);
  } on FileSystemException catch (e) {
    port.send(['err', 'fs', e.osError?.errorCode ?? -1]);
  } on Object {
    port.send(['err', 'other', 0]);
  }
}

const int _chunk = 1024 * 1024;

String _sha256OfFile(String path, void Function(int bytes) onRead) {
  final output = _DigestSink();
  final input = sha256.startChunkedConversion(output);
  final raf = File(path).openSync();
  try {
    while (true) {
      final bytes = raf.readSync(_chunk);
      if (bytes.isEmpty) break;
      input.add(bytes);
      onRead(bytes.length);
    }
  } finally {
    raf.closeSync();
  }
  input.close();
  return output.value!.toString();
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

void _packEntry(List<Object?> args) => _guarded(args, (payload) {
  final port = args[0]! as SendPort;
  final job = payload as PackJob;
  final sizes = [for (final i in job.items) File(i.sourcePath).lengthSync()];
  // Each file is read twice: once to hash, once to store.
  final total = sizes.fold(0, (a, b) => a + b) * 2;
  var done = 0;
  var lastReport = 0;
  void advance(int bytes) {
    done += bytes;
    if (done - lastReport >= 512 * 1024 || done == total) {
      lastReport = done;
      port.send(['p', done, total]);
    }
  }

  final entries = <ManifestEntry>[];
  final encoder = ZipFileEncoder()
    ..create(job.outputPath, level: ZipFileEncoder.store);
  var closed = false;
  try {
    for (final (i, item) in job.items.indexed) {
      final hash = _sha256OfFile(item.sourcePath, advance);
      encoder.addFileSync(
        File(item.sourcePath),
        item.entry,
        item.compress ? 6 : ZipFileEncoder.store,
      );
      advance(sizes[i]);
      entries.add(
        ManifestEntry(path: item.entry, size: sizes[i], sha256: hash),
      );
    }
    final manifest = BackupManifest(
      createdAt: job.createdAt,
      entries: entries,
      documentCount: job.documentCount,
      folderCount: job.folderCount,
      vaultFileCount: job.vaultFileCount,
    );
    final json = manifest.encode();
    encoder
      ..addArchiveFile(ArchiveFile.string(BackupFormat.manifestPath, json))
      ..closeSync();
    closed = true;
    return json;
  } finally {
    if (!closed) {
      try {
        encoder.closeSync();
      } on Object {
        // The partial archive is deleted by the caller.
      }
    }
  }
});

Archive _open(String zipPath, InputFileStream input) {
  try {
    return ZipDecoder().decodeStream(input);
  } on Object {
    throw const BackupFormatException(BackupProblem.notABackup);
  }
}

String _manifestJson(Archive archive) {
  final file = archive.findFile(BackupFormat.manifestPath);
  if (file == null || !file.isFile) {
    throw const BackupFormatException(BackupProblem.notABackup);
  }
  if (file.size > BackupFormat.maxManifestBytes) {
    throw const BackupFormatException(BackupProblem.damaged);
  }
  try {
    return utf8.decode(file.readBytes() ?? const []);
  } on Object {
    throw const BackupFormatException(BackupProblem.damaged);
  }
}

void _manifestEntry(List<Object?> args) => _guarded(args, (payload) {
  final zipPath = payload as String;
  final input = InputFileStream(zipPath);
  try {
    final json = _manifestJson(_open(zipPath, input));
    // Validate here too, so the main isolate only gets a usable manifest.
    BackupManifest.fromJson(jsonDecode(json));
    return json;
  } on FormatException {
    throw const BackupFormatException(BackupProblem.damaged);
  } finally {
    input.closeSync();
  }
});

void _extractEntry(List<Object?> args) => _guarded(args, (payload) {
  final port = args[0]! as SendPort;
  final [zipPath as String, stagingDir as String] = payload as List<Object?>;
  final input = InputFileStream(zipPath);
  try {
    final archive = _open(zipPath, input);
    final BackupManifest manifest;
    try {
      manifest = BackupManifest.fromJson(jsonDecode(_manifestJson(archive)));
    } on FormatException {
      throw const BackupFormatException(BackupProblem.damaged);
    }
    // Extracted, then hashed again.
    final total = manifest.totalBytes * 2;
    var done = 0;
    for (final entry in manifest.entries) {
      final file = archive.findFile(entry.path);
      if (file == null || !file.isFile || file.size != entry.size) {
        throw const BackupFormatException(BackupProblem.damaged);
      }
      final target = BackupArchiver.stagedPath(stagingDir, entry.path);
      Directory(p.dirname(target)).createSync(recursive: true);
      final output = OutputFileStream(target);
      try {
        file.writeContent(output);
      } on FileSystemException {
        rethrow;
      } on Object {
        throw const BackupFormatException(BackupProblem.damaged);
      } finally {
        output.closeSync();
        file.closeSync();
      }
      done += entry.size;
      port.send(['p', done, total]);
      final written = File(target).lengthSync();
      final hash = _sha256OfFile(target, (_) {});
      if (written != entry.size || hash != entry.sha256) {
        throw const BackupFormatException(BackupProblem.damaged);
      }
      done += entry.size;
      port.send(['p', done, total]);
    }
    return null;
  } finally {
    input.closeSync();
  }
});
