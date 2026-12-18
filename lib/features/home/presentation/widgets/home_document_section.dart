import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_routes.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/extensions/date_format_extension.dart';
import '../../../../shared/models/library_models.dart';
import '../../../../shared/widgets/library_tiles.dart';
import '../../../files/presentation/widgets/library_actions.dart';
import 'home_section_title.dart';

class HomeDocumentSection extends StatelessWidget {
  const HomeDocumentSection({
    super.key,
    required this.title,
    required this.documents,
    this.showLastOpened = false,
    this.showOpenCount = false,
  });

  final String title;
  final List<Document> documents;
  final bool showLastOpened;
  final bool showOpenCount;

  @override
  Widget build(BuildContext context) {
    if (documents.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionTitle(title),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Material(
            color: context.colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                children: [
                  for (final doc in documents)
                    DocumentListTile(
                      document: doc,
                      subtitle: _subtitle(context, doc),
                      onTap: () => context.push(AppRoutes.viewer(doc.id)),
                      onMore: () =>
                          LibraryActions.showDocumentMenu(context, doc),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  String? _subtitle(BuildContext context, Document doc) {
    if (showOpenCount) {
      return doc.openCount == 1
          ? 'Opened once'
          : 'Opened ${doc.openCount} times';
    }
    final opened = doc.lastAccessedAt;
    if (showLastOpened && opened != null) {
      return 'Opened ${opened.formatDateTime(context)}';
    }
    return null;
  }
}
