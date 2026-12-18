import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../shared/extensions/context_extensions.dart';
import '../../domain/vault_models.dart';
import 'vault_no_preview.dart';

class VaultImagePreview extends StatefulWidget {
  const VaultImagePreview(this.opened, {super.key});

  final OpenedVaultItem opened;

  @override
  State<VaultImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<VaultImagePreview> {
  late final MemoryImage _image = MemoryImage(widget.opened.bytes);

  @override
  void dispose() {
    // Do not leave the decoded picture in the app's image cache.
    unawaited(_image.evict());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.colors.surfaceContainerHighest,
      child: InteractiveViewer(
        maxScale: 8,
        child: Center(
          child: Image(
            image: _image,
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) => VaultNoPreview(
              item: widget.opened.item,
              message: 'This image could not be shown. It may be damaged.',
            ),
          ),
        ),
      ),
    );
  }
}
