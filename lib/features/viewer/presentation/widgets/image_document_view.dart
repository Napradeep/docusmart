import 'package:flutter/material.dart';

import '../../../../shared/widgets/state_views.dart';
import '../../domain/viewer_models.dart';
import 'file_fallback_view.dart';
import 'viewer_menu.dart';

/// Shows JPG, PNG, WEBP, GIF and BMP files with pinch and double-tap zoom.
class ImageDocumentView extends StatefulWidget {
  const ImageDocumentView({super.key, required this.document});

  final ViewerDocument document;

  /// Images are decoded at most this many pixels on the longest side, so a
  /// huge photo cannot exhaust memory. Plenty for 8x zoom on a phone.
  static const int maxDecodeSize = 4096;

  @override
  State<ImageDocumentView> createState() => _ImageDocumentViewState();
}

class _ImageDocumentViewState extends State<ImageDocumentView>
    with SingleTickerProviderStateMixin {
  static const double _doubleTapScale = 2.5;

  final _transform = TransformationController();
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(_onAnimate);
  Animation<Matrix4>? _zoom;
  Offset _tapPosition = Offset.zero;

  late final ImageProvider _image = ResizeImage(
    FileImage(widget.document.file),
    width: ImageDocumentView.maxDecodeSize,
    height: ImageDocumentView.maxDecodeSize,
    policy: ResizeImagePolicy.fit,
  );

  @override
  void dispose() {
    _animation.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _onAnimate() {
    final zoom = _zoom;
    if (zoom != null) _transform.value = zoom.value;
  }

  void _onDoubleTap() {
    final zoomedIn = _transform.value.getMaxScaleOnAxis() > 1.01;
    final Matrix4 target;
    if (zoomedIn) {
      target = Matrix4.identity();
    } else {
      final p = _tapPosition;
      target = Matrix4.identity()
        ..translateByDouble(
          -p.dx * (_doubleTapScale - 1),
          -p.dy * (_doubleTapScale - 1),
          0,
          1,
        )
        ..scaleByDouble(_doubleTapScale, _doubleTapScale, 1, 1);
    }
    _zoom = Matrix4Tween(
      begin: _transform.value,
      end: target,
    ).animate(CurvedAnimation(parent: _animation, curve: Curves.easeOut));
    _animation.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.document.document;
    return Scaffold(
      appBar: AppBar(
        title: Text(doc.name, overflow: TextOverflow.ellipsis),
        actions: [ViewerMenuButton(document: doc)],
      ),
      body: Image(
        image: _image,
        // The error and loading states replace the zoomable area entirely.
        errorBuilder: (context, error, stackTrace) =>
            FileFallbackView(document: doc, reason: FallbackReason.unreadable),
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame == null && !wasSynchronouslyLoaded) {
            return const LoadingView(label: 'Loading image…');
          }
          return GestureDetector(
            onDoubleTapDown: (details) => _tapPosition = details.localPosition,
            onDoubleTap: _onDoubleTap,
            child: InteractiveViewer(
              transformationController: _transform,
              maxScale: 8,
              child: SizedBox.expand(child: child),
            ),
          );
        },
        fit: BoxFit.contain,
        gaplessPlayback: true,
        semanticLabel: doc.name,
      ),
    );
  }
}
