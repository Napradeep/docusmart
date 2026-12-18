import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../domain/ocr_models.dart';
import '../bloc/ocr_bloc.dart';
import 'ocr_language_selector.dart';
import 'ocr_accuracy_note.dart';

class OcrSetupView extends StatelessWidget {
  const OcrSetupView({super.key, required this.state});

  final OcrState state;

  @override
  Widget build(BuildContext context) {
    final source = state.source;
    final what = switch (source) {
      OcrImagesSource(:final paths) =>
        paths.length == 1 ? '1 image' : '${paths.length} images',
      OcrDocumentSource() => state.documentName ?? 'This document',
    };
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Text(what, style: context.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xl),
        Text('Language', style: context.textTheme.labelLarge),
        const SizedBox(height: AppSpacing.sm),
        OcrLanguageSelector(language: state.language),
        if (state.language == OcrLanguage.tamilEnglish) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Works best when each line is in one language. Lines that mix '
            'Tamil and English words may be read less accurately.',
            style: context.textTheme.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        const OcrAccuracyNote(),
        const SizedBox(height: AppSpacing.xl),
        FilledButton.icon(
          onPressed: () =>
              context.read<OcrBloc>().add(const OcrRecognizeRequested()),
          icon: const Icon(Icons.document_scanner_outlined),
          label: const Text('Recognise text'),
        ),
      ],
    );
  }
}
