import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_routes.dart';
import '../../../ocr/domain/ocr_models.dart';

import '../../../../shared/models/library_models.dart';
import '../../../files/presentation/widgets/library_actions.dart';

/// Extra entries a viewer can put above the common ones.
class ViewerMenuEntry {
  const ViewerMenuEntry({
    required this.icon,
    required this.label,
    required this.onSelected,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onSelected;
  final bool enabled;
}

/// Overflow menu shared by every viewer: Share, Open with another app,
/// Details, Recognise text (PDFs and images), plus viewer-specific
/// [entries].
class ViewerMenuButton extends StatelessWidget {
  const ViewerMenuButton({
    super.key,
    required this.document,
    this.entries = const [],
  });

  final Document document;
  final List<ViewerMenuEntry> entries;

  @override
  Widget build(BuildContext context) {
    // Indices: viewer entries first, then the three common actions.
    final common = entries.length;
    return PopupMenuButton<int>(
      tooltip: 'More options',
      onSelected: (index) {
        if (index < common) {
          entries[index].onSelected();
          return;
        }
        switch (index - common) {
          case 0:
            // This button's context gives the share sheet an anchor (iPad).
            LibraryActions.share(context, {document.id});
          case 1:
            LibraryActions.openExternally(context, document);
          case 2:
            LibraryActions.showDetails(context, document);
          case 3:
            context.push(AppRoutes.ocrDocument(document.id));
        }
      },
      itemBuilder: (context) => [
        for (final (i, entry) in entries.indexed)
          PopupMenuItem(
            value: i,
            enabled: entry.enabled,
            child: ListTile(
              leading: Icon(entry.icon),
              title: Text(entry.label),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (entries.isNotEmpty) const PopupMenuDivider(),
        PopupMenuItem(
          value: common,
          child: const ListTile(
            leading: Icon(Icons.share_outlined),
            title: Text('Share'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: common + 1,
          child: const ListTile(
            leading: Icon(Icons.open_in_new_rounded),
            title: Text('Open with another app'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: common + 2,
          child: const ListTile(
            leading: Icon(Icons.info_outline_rounded),
            title: Text('Details'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        if (document.supportsOcr)
          PopupMenuItem(
            value: common + 3,
            child: const ListTile(
              leading: Icon(Icons.text_snippet_outlined),
              title: Text('Recognise text'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
      ],
    );
  }
}
