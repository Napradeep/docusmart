import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/models/library_models.dart';
import '../../../../shared/widgets/library_tiles.dart';
import '../../../files/presentation/widgets/library_actions.dart';

/// Why a file is shown as details instead of a preview.
enum FallbackReason {
  /// DocuSmart has no viewer for this type (Office files and others).
  unsupported,

  /// The viewer tried and failed: the file is damaged or not what its
  /// extension says.
  unreadable,

  /// A text-type file that contains binary data.
  notText,
}

/// File details with "Open with another app", shown instead of a preview.
///
/// Used for unsupported types and for files that failed to render, so the
/// viewer never shows a blank screen.
class FileFallbackView extends StatelessWidget {
  const FileFallbackView({
    super.key,
    required this.document,
    required this.reason,
  });

  final Document document;
  final FallbackReason reason;

  String get _message => switch (reason) {
    FallbackReason.unsupported =>
      'DocuSmart cannot preview '
          '${document.extension.isEmpty ? 'this type of file' : '.${document.extension.toLowerCase()} files'}. '
          'Open it in another app installed on your device.',
    FallbackReason.unreadable =>
      'This file could not be displayed. It may be damaged or saved in a '
          'format DocuSmart cannot read.',
    FallbackReason.notText =>
      'This file does not contain readable text. '
          'Try opening it in another app.',
  };

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FileTypeBadge(document: document, size: 72),
              const SizedBox(height: AppSpacing.lg),
              Text(
                document.name,
                textAlign: TextAlign.center,
                style: context.textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                documentSubtitle(context, document),
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    reason == FallbackReason.unsupported
                        ? Icons.info_outline_rounded
                        : Icons.broken_image_outlined,
                    size: 20,
                    color: context.colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      _message,
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton.icon(
                onPressed: () =>
                    LibraryActions.openExternally(context, document),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Open with another app'),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.sm,
                children: [
                  Builder(
                    builder: (buttonContext) => OutlinedButton.icon(
                      onPressed: () =>
                          LibraryActions.share(buttonContext, {document.id}),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share'),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        LibraryActions.showDetails(context, document),
                    icon: const Icon(Icons.info_outline_rounded),
                    label: const Text('Details'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
