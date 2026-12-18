import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';

/// A responsive grid of PDF page previews for quick navigation.
class PdfThumbnailSheet extends StatelessWidget {
  const PdfThumbnailSheet({
    super.key,
    required this.document,
    required this.currentPage,
  });

  final PdfDocument document;
  final int currentPage;

  @override
  Widget build(BuildContext context) {
    final pageCount = document.pages.length;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: GridView.builder(
        padding: const EdgeInsets.all(AppSpacing.lg),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 140,
          childAspectRatio: 0.66,
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
        ),
        itemCount: pageCount,
        itemBuilder: (context, index) {
          final page = index + 1;
          final selected = page == currentPage;
          return InkWell(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: () => Navigator.of(context).pop(page),
            child: Column(
              children: [
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: selected
                            ? context.colors.primary
                            : context.colors.outlineVariant,
                        width: selected ? 2.5 : 1,
                      ),
                    ),
                    child: PdfPageView(
                      document: document,
                      pageNumber: page,
                      maximumDpi: 72,
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '$page',
                  style: context.textTheme.labelMedium?.copyWith(
                    color: selected ? context.colors.primary : null,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
