import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/services/thumbnail_cache.dart';
import '../models/document_enums.dart';

/// The thumbnail of one library file as an [ImageProvider], so Flutter's
/// image cache keeps recently shown thumbnails in memory. Fails (and the
/// caller shows its icon) when the file cannot be drawn.
@immutable
class DocumentThumbnailImage extends ImageProvider<DocumentThumbnailImage> {
  const DocumentThumbnailImage({
    required this.cache,
    required this.checksum,
    required this.path,
    required this.type,
  });

  final ThumbnailCache cache;
  final String checksum;
  final String path;
  final DocumentFileType type;

  @override
  Future<DocumentThumbnailImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    DocumentThumbnailImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_load(decode));

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    final bytes = await cache.load(checksum: checksum, path: path, type: type);
    if (bytes == null) {
      throw StateError('No thumbnail for this file.');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await decode(buffer);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return ImageInfo(image: frame.image);
  }

  // Same content, same picture: copies share one cache entry.
  @override
  bool operator ==(Object other) =>
      other is DocumentThumbnailImage && other.checksum == checksum;

  @override
  int get hashCode => checksum.hashCode;
}
