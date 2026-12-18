import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../shared/extensions/date_format_extension.dart';
import '../../../../shared/widgets/state_views.dart';
import '../bloc/viewer_bloc.dart';

/// Lists a PDF's saved bookmarks and supports navigation or removal.
class PdfBookmarksSheet extends StatelessWidget {
  const PdfBookmarksSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ViewerBloc>().state;
    final bookmarks = state.bookmarks;
    if (bookmarks.isEmpty) {
      return const SizedBox(
        height: 260,
        child: EmptyStateView(
          icon: Icons.bookmark_outline_rounded,
          title: 'No bookmarks yet',
          message: 'Tap the bookmark icon to save the page you are reading.',
        ),
      );
    }
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final bookmark in bookmarks)
            ListTile(
              leading: const Icon(Icons.bookmark_rounded),
              title: Text(bookmark.label ?? 'Page ${bookmark.pageNumber}'),
              subtitle: Text(
                'Added ${bookmark.createdAt.formatDateTime(context)}',
              ),
              selected: bookmark.pageNumber == state.currentPage,
              onTap: () => Navigator.of(context).pop(bookmark.pageNumber),
              trailing: IconButton(
                tooltip: 'Remove bookmark',
                onPressed: () => context.read<ViewerBloc>().add(
                  ViewerBookmarkToggled(bookmark.pageNumber),
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
        ],
      ),
    );
  }
}
