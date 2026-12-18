import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/widgets/state_views.dart';
import '../bloc/ocr_bloc.dart';
import 'ocr_language_selector.dart';
import 'ocr_page_text_card.dart';

class OcrResultView extends StatelessWidget {
  const OcrResultView({super.key, required this.state});

  final OcrState state;

  @override
  Widget build(BuildContext context) {
    final editable = state.status == OcrStatus.ready;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xxl,
      ),
      children: [
        Row(
          children: [
            Icon(
              Icons.translate_rounded,
              size: 18,
              color: context.colors.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                state.language.label,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        if (state.usedEmbeddedText) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Some pages already contained text; it was used as it is.',
            style: context.textTheme.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Accuracy depends on image quality. Check and correct the text '
          'below.',
          style: context.textTheme.bodySmall?.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (!state.hasText)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: EmptyStateView(
              icon: Icons.text_fields_rounded,
              title: 'No text found',
              message:
                  'Try a sharper, well-lit image or another language, then '
                  'recognise again.',
              action: FilledButton.tonal(
                onPressed: () =>
                    context.read<OcrBloc>().add(const OcrRecognizeRequested()),
                child: const Text('Recognise again'),
              ),
            ),
          ),
        if (!state.hasText) OcrLanguageSelector(language: state.language),
        if (state.hasText)
          for (final page in state.pages)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: OcrPageTextCard(
                key: ValueKey(page.pageNumber),
                page: page,
                enabled: editable,
                showNumber: state.pages.length > 1,
              ),
            ),
      ],
    );
  }
}
