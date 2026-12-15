import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/errors/app_failure.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../domain/page_models.dart';
import 'bloc/page_capture_bloc.dart';
import 'widgets/page_capture_listener.dart';

/// Scanner tab. Expects a [PageCaptureBloc] above it.
class ScannerScreen extends StatelessWidget {
  const ScannerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PageCaptureBloc>().state;
    final busy = state.status == PageCaptureStatus.busy;
    final bloc = context.read<PageCaptureBloc>();
    return PageCaptureListener(
      showErrors: false,
      child: Scaffold(
        appBar: AppBar(title: const Text('Scanner')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.document_scanner_outlined,
                    size: 72,
                    color: context.colors.primary,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Scan paper documents',
                    style: context.textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'The scanner finds the page edges, crops and straightens '
                    'each page. Add as many pages as you need, then adjust '
                    'them and save as a PDF or as images.',
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (state.status == PageCaptureStatus.failure) ...[
                    const SizedBox(height: AppSpacing.lg),
                    _FailureCard(failure: state.failure!),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => bloc.add(const CaptureScanRequested()),
                      icon: busy && state.workflow == PageWorkflow.scan
                          ? const _ButtonSpinner()
                          : const Icon(Icons.camera_alt_outlined),
                      label: const Text('Scan document'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => bloc.add(
                              const CapturePickRequested(PageWorkflow.scan),
                            ),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Choose images instead'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: context.colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          'Scans are processed and stored on this device only.',
                          style: context.textTheme.bodySmall?.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FailureCard extends StatelessWidget {
  const _FailureCard({required this.failure});

  final AppFailure failure;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: context.colors.errorContainer,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: context.colors.onErrorContainer,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                failure.message,
                style: TextStyle(color: context.colors.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ButtonSpinner extends StatelessWidget {
  const _ButtonSpinner();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}
