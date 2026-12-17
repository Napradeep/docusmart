import 'package:flutter/material.dart';

import '../../core/di/injection.dart';
import '../../core/errors/app_exception.dart';
import '../../core/services/app_storage_service.dart';
import '../../core/services/thumbnail_cache.dart';
import '../../core/theme/app_theme.dart';
import '../extensions/byte_size_extension.dart';
import '../extensions/context_extensions.dart';
import '../extensions/date_format_extension.dart';
import '../models/library_models.dart';
import 'document_thumbnail.dart';
import 'file_type_visuals.dart';

/// Square badge for a document: a thumbnail of PDFs and pictures once it
/// is drawn, otherwise (and while it loads) the icon for its type.
class FileTypeBadge extends StatelessWidget {
  const FileTypeBadge({super.key, required this.document, this.size = 40});

  final Document document;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = document.fileType.colorFor(context.theme.brightness);
    final icon = Icon(document.fileType.icon, color: color, size: size * 0.55);
    final thumbnail = _thumbnail();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: thumbnail == null
          ? icon
          : Image(
              image: thumbnail,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              frameBuilder: (context, child, frame, synchronous) =>
                  frame == null ? Center(child: icon) : child,
              errorBuilder: (context, error, stackTrace) => Center(child: icon),
            ),
    );
  }

  DocumentThumbnailImage? _thumbnail() {
    if (!ThumbnailCache.supports(document.fileType) ||
        !getIt.isRegistered<ThumbnailCache>() ||
        !getIt.isRegistered<AppStorageService>()) {
      return null;
    }
    final String path;
    try {
      path = getIt<AppStorageService>().resolve(document.relativePath).path;
    } on PathTraversalException {
      return null;
    }
    return DocumentThumbnailImage(
      cache: getIt<ThumbnailCache>(),
      checksum: document.checksum,
      path: path,
      type: document.fileType,
    );
  }
}

class _FolderBadge extends StatelessWidget {
  const _FolderBadge({this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.colors.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Icon(
        Icons.folder_rounded,
        color: context.colors.onPrimaryContainer,
        size: size * 0.55,
      ),
    );
  }
}

class _SelectionMark extends StatelessWidget {
  const _SelectionMark();

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 20,
    backgroundColor: context.colors.primary,
    child: Icon(Icons.check_rounded, color: context.colors.onPrimary),
  );
}

String documentSubtitle(BuildContext context, Document doc) =>
    '${doc.fileType.label} · ${doc.sizeBytes.toReadableSize()} · '
    '${doc.createdAt.formatDate(context)}';

String folderSubtitle(Folder folder) =>
    folder.itemCount == 1 ? '1 item' : '${folder.itemCount} items';

class DocumentListTile extends StatelessWidget {
  const DocumentListTile({
    super.key,
    required this.document,
    required this.onTap,
    this.onLongPress,
    this.onMore,
    this.selected = false,
    this.subtitle,
  });

  final Document document;

  /// Null for a header that only shows the item, such as atop its menu.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Shows a ⋮ button when set.
  final VoidCallback? onMore;
  final bool selected;

  /// Overrides the default "type · size · date" line.
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: selected,
      selectedTileColor: context.colors.secondaryContainer.withValues(
        alpha: 0.5,
      ),
      leading: selected
          ? const _SelectionMark()
          : FileTypeBadge(document: document),
      title: Row(
        children: [
          Flexible(
            child: Text(
              document.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (document.isFavorite) ...[
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.star_rounded, size: 16, color: context.colors.tertiary),
          ],
        ],
      ),
      subtitle: Text(
        subtitle ?? documentSubtitle(context, document),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: onMore == null
          ? null
          : IconButton(
              tooltip: 'More options',
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: onMore,
            ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

class FolderListTile extends StatelessWidget {
  const FolderListTile({
    super.key,
    required this.folder,
    required this.onTap,
    this.onLongPress,
    this.onMore,
    this.selected = false,
    this.subtitle,
  });

  final Folder folder;

  /// Null for a header that only shows the folder, such as atop its menu.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMore;
  final bool selected;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: selected,
      selectedTileColor: context.colors.secondaryContainer.withValues(
        alpha: 0.5,
      ),
      leading: selected ? const _SelectionMark() : const _FolderBadge(),
      title: Text(folder.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle ?? folderSubtitle(folder)),
      trailing: onMore == null
          ? null
          : IconButton(
              tooltip: 'More options',
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: onMore,
            ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// Grid card for a document or folder.
class LibraryGridCard extends StatelessWidget {
  const LibraryGridCard.document({
    super.key,
    required Document this.document,
    required this.onTap,
    this.onLongPress,
    this.onMore,
    this.selected = false,
  }) : folder = null;

  const LibraryGridCard.folder({
    super.key,
    required Folder this.folder,
    required this.onTap,
    this.onLongPress,
    this.onMore,
    this.selected = false,
  }) : document = null;

  final Document? document;
  final Folder? folder;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMore;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final doc = document;
    final title = doc?.name ?? folder!.name;
    final subtitle = doc != null
        ? doc.sizeBytes.toReadableSize()
        : folderSubtitle(folder!);
    return Card(
      clipBehavior: Clip.antiAlias,
      color: selected ? context.colors.secondaryContainer : null,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (selected)
                    const _SelectionMark()
                  else if (doc != null)
                    FileTypeBadge(document: doc, size: 44)
                  else
                    const _FolderBadge(size: 44),
                  const Spacer(),
                  if (doc?.isFavorite ?? false)
                    Icon(
                      Icons.star_rounded,
                      size: 18,
                      color: context.colors.tertiary,
                    ),
                  if (onMore != null)
                    SizedBox(
                      width: 32,
                      height: 32,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: 'More options',
                        icon: const Icon(Icons.more_vert_rounded, size: 20),
                        onPressed: onMore,
                      ),
                    ),
                ],
              ),
              const Spacer(),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                subtitle,
                maxLines: 1,
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
