import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/models/document_enums.dart';
import '../../../../shared/widgets/file_type_visuals.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../domain/vault_models.dart';
import 'vault_image_preview.dart';
import 'vault_text_preview.dart';
import 'vault_no_preview.dart';

class VaultItemPreview extends StatelessWidget {
  const VaultItemPreview(this.opened, {super.key});

  final OpenedVaultItem opened;

  @override
  Widget build(BuildContext context) {
    final item = opened.item;
    return switch (item.fileType) {
      DocumentFileType.pdf => PdfViewer.data(
        opened.bytes,
        // Unique per item so pdfrx never mixes up two vault files.
        sourceName: 'vault-item-${item.id}',
        params: PdfViewerParams(
          backgroundColor: context.colors.surfaceContainerHighest,
          loadingBannerBuilder: (context, downloaded, total) =>
              const LoadingView(label: 'Opening PDF…'),
          errorBannerBuilder: (context, error, stackTrace, ref) =>
              VaultNoPreview(
                item: item,
                message: error is PdfPasswordException
                    ? 'This PDF is password protected. Share it to open it '
                          'in another app.'
                    : 'This PDF could not be shown. It may be damaged.',
              ),
        ),
      ),
      DocumentFileType.image => VaultImagePreview(opened),
      DocumentFileType.text => VaultTextPreview(opened),
      _ => VaultNoPreview(
        item: item,
        message:
            'DocuSmart cannot show ${item.fileType.label} files. Share it to '
            'open it in another app.',
      ),
    };
  }
}
