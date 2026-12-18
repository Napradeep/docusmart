import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../bloc/ocr_bloc.dart';

class OcrProgressView extends StatelessWidget {
  const OcrProgressView({super.key, required this.state});

  final OcrState state;

  @override
  Widget build(BuildContext context) {
    final progress = state.progress;
    final known = progress != null && progress.total > 0;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Recognising text…', style: context.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.lg),
            LinearProgressIndicator(value: known ? progress.fraction : null),
            const SizedBox(height: AppSpacing.sm),
            if (known)
              Text(
                'Page ${(progress.done + 1).clamp(1, progress.total)} of '
                '${progress.total}',
                style: context.textTheme.bodySmall,
              ),
            const SizedBox(height: AppSpacing.xl),
            OutlinedButton(
              onPressed: () =>
                  context.read<OcrBloc>().add(const OcrCancelRequested()),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
