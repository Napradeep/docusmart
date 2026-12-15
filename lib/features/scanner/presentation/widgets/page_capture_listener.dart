import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_routes.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../ocr/domain/ocr_models.dart';
import '../../domain/page_models.dart';
import '../bloc/page_capture_bloc.dart';

/// What the page editor route needs to open.
final class PageEditorRequest {
  const PageEditorRequest({required this.workflow, required this.paths});

  final PageWorkflow workflow;
  final List<String> paths;
}

/// Opens the page editor when a [PageCaptureBloc] above has captured pages,
/// and reports skipped files. Set [showErrors] to show failures as a
/// SnackBar (screens that show them inline leave it off).
class PageCaptureListener extends StatelessWidget {
  const PageCaptureListener({
    super.key,
    required this.child,
    this.showErrors = true,
  });

  final Widget child;
  final bool showErrors;

  @override
  Widget build(BuildContext context) {
    return BlocListener<PageCaptureBloc, PageCaptureState>(
      listenWhen: (previous, current) => previous.status != current.status,
      listener: (context, state) {
        switch (state.status) {
          case PageCaptureStatus.captured:
            final captured = state.captured!;
            context.read<PageCaptureBloc>().add(const CaptureHandled());
            if (captured.skipped > 0) {
              context.showMessage(
                captured.skipped == 1
                    ? '1 file was skipped because it is not a readable image.'
                    : '${captured.skipped} files were skipped because they '
                          'are not readable images.',
              );
            }
            if (state.workflow == PageWorkflow.ocr) {
              context.push(
                AppRoutes.ocrImages,
                extra: OcrImagesSource(captured.paths),
              );
              return;
            }
            context.push(
              AppRoutes.pageEditor,
              extra: PageEditorRequest(
                workflow: state.workflow,
                paths: captured.paths,
              ),
            );
          case PageCaptureStatus.failure when showErrors:
            context.showMessage(state.failure!.message, isError: true);
          case _:
            break;
        }
      },
      child: child,
    );
  }
}
