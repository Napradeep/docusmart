import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:docusmart/core/services/thumbnail_cache.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_helpers.dart';

/// Holds every render until [open] completes, counting those in progress.
class _GatedRenderer implements ThumbnailRenderer {
  final open = Completer<void>();
  int running = 0;
  int most = 0;

  @override
  Future<Uint8List?> render(String path, DocumentFileType type, int max) async {
    running++;
    if (running > most) most = running;
    await open.future;
    running--;
    return Uint8List.fromList([1, 2, 3]);
  }
}

void main() {
  late Directory dir;
  late FakeThumbnailRenderer renderer;
  late ThumbnailCache cache;
  final a = 'a' * 64;
  final b = 'b' * 64;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('thumbs');
    renderer = FakeThumbnailRenderer()
      ..result = Uint8List.fromList([137, 80, 78, 71]);
    cache = ThumbnailCache(
      Directory(p.join(dir.path, 'thumbnails')),
      renderer,
      silentLogger(),
    );
  });
  tearDown(() => dir.delete(recursive: true));

  test('draws once, keeps it on disk and reads it back', () async {
    final first = await cache.load(
      checksum: a,
      path: '/x.pdf',
      type: DocumentFileType.pdf,
    );
    expect(first, [137, 80, 78, 71]);
    expect(File(p.join(dir.path, 'thumbnails', '$a.png')).existsSync(), isTrue);

    // A new cache (next app start) reads the file instead of drawing.
    final again = ThumbnailCache(
      Directory(p.join(dir.path, 'thumbnails')),
      renderer,
      silentLogger(),
    );
    expect(
      await again.load(checksum: a, path: '/x.pdf', type: DocumentFileType.pdf),
      first,
    );
    expect(renderer.paths, ['/x.pdf']);
  });

  test('only PDFs and pictures; other types and odd keys get none', () async {
    expect(
      await cache.load(
        checksum: a,
        path: '/x.docx',
        type: DocumentFileType.word,
      ),
      isNull,
    );
    expect(
      await cache.load(
        checksum: '../../escape',
        path: '/x.pdf',
        type: DocumentFileType.pdf,
      ),
      isNull,
    );
    expect(renderer.paths, isEmpty);
  });

  test('a file that cannot be drawn is not tried again', () async {
    renderer.result = null;
    for (var i = 0; i < 3; i++) {
      expect(
        await cache.load(
          checksum: a,
          path: '/x.pdf',
          type: DocumentFileType.pdf,
        ),
        isNull,
      );
    }
    expect(renderer.paths, hasLength(1));
  });

  test('remove deletes the picture; clear deletes all', () async {
    await cache.load(checksum: a, path: '/a.pdf', type: DocumentFileType.pdf);
    await cache.load(checksum: b, path: '/b.jpg', type: DocumentFileType.image);
    await cache.remove([a]);
    expect(
      File(p.join(dir.path, 'thumbnails', '$a.png')).existsSync(),
      isFalse,
    );
    expect(File(p.join(dir.path, 'thumbnails', '$b.png')).existsSync(), isTrue);

    await cache.clear();
    expect(Directory(p.join(dir.path, 'thumbnails')).existsSync(), isFalse);
  });

  test('draws at most two at a time and shares a request', () async {
    final gated = _GatedRenderer();
    final busy = ThumbnailCache(
      Directory(p.join(dir.path, 'thumbnails')),
      gated,
      silentLogger(),
    );
    final loads = [
      for (var i = 0; i < 5; i++)
        busy.load(
          checksum: '${i}0' * 32,
          path: '/$i.pdf',
          type: DocumentFileType.pdf,
        ),
      // The same file again while it is being drawn.
      busy.load(
        checksum: '00' * 32,
        path: '/0.pdf',
        type: DocumentFileType.pdf,
      ),
    ];
    await pumpEventQueue();
    expect(gated.running, 2);
    gated.open.complete();
    final results = await Future.wait(loads);
    expect(results.every((r) => r != null), isTrue);
    expect(gated.most, 2);
  });

  test('removal waits for an in-flight render before deleting', () async {
    final gated = _GatedRenderer();
    final busy = ThumbnailCache(
      Directory(p.join(dir.path, 'thumbnails')),
      gated,
      silentLogger(),
    );
    final load = busy.load(
      checksum: a,
      path: '/a.pdf',
      type: DocumentFileType.pdf,
    );
    await pumpEventQueue();
    final removal = busy.remove([a]);
    gated.open.complete();
    await load;
    await removal;
    expect(
      File(p.join(dir.path, 'thumbnails', '$a.png')).existsSync(),
      isFalse,
    );
  });
}
