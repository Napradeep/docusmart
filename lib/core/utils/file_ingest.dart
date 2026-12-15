import 'dart:io';

import 'package:crypto/crypto.dart';

import 'cancel_token.dart';

/// Result of [FileIngest.writeStream].
final class IngestResult {
  const IngestResult({
    required this.sizeBytes,
    required this.sha256,
    required this.header,
  });

  final int sizeBytes;

  /// Lower-case hex SHA-256.
  final String sha256;

  /// First bytes of the file, for type sniffing.
  final List<int> header;
}

abstract final class FileIngest {
  static const int headerLength = 64;

  /// Streams [source] into [destination] while computing its SHA-256, in a
  /// single pass with back-pressure, so memory use stays small for big files.
  ///
  /// On error or cancellation the partial [destination] file is deleted.
  static Future<IngestResult> writeStream(
    Stream<List<int>> source,
    File destination, {
    CancelToken? cancelToken,
    void Function(int bytesWritten)? onProgress,
  }) async {
    final digestSink = _DigestSink();
    final hasher = sha256.startChunkedConversion(digestSink);
    final header = <int>[];
    var size = 0;
    final sink = destination.openWrite();
    try {
      await sink.addStream(
        source.map((chunk) {
          cancelToken?.throwIfCancelled();
          hasher.add(chunk);
          if (header.length < headerLength) {
            header.addAll(chunk.take(headerLength - header.length));
          }
          size += chunk.length;
          onProgress?.call(size);
          return chunk;
        }),
      );
      await sink.flush();
      await sink.close();
      hasher.close();
      return IngestResult(
        sizeBytes: size,
        sha256: digestSink.value.toString(),
        header: List.unmodifiable(header),
      );
    } on Object {
      try {
        await sink.close();
      } on Object {
        // The sink may already be broken; deleting the file is what matters.
      }
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
  }

  /// SHA-256 of an existing file (lower-case hex).
  static Future<String> sha256OfFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get value => _value!;

  @override
  void add(Digest data) => _value = data;

  @override
  void close() {}
}
