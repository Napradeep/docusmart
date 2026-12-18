import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_routes.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../files/presentation/bloc/file_operations_bloc.dart';
import '../../../scanner/domain/page_models.dart';
import '../../../scanner/presentation/bloc/page_capture_bloc.dart';
import 'home_quick_action_tile.dart';

class HomeQuickActions extends StatelessWidget {
  const HomeQuickActions({super.key});

  @override
  Widget build(BuildContext context) {
    final capture = context.read<PageCaptureBloc>();
    final busy = context.select<PageCaptureBloc, bool>(
      (b) => b.state.status == PageCaptureStatus.busy,
    );
    final operations = context.read<FileOperationsBloc>();
    final palette = context.palette;
    final actions = [
      (
        Icons.chrome_reader_mode_rounded,
        'Open PDF',
        palette.red,
        () => operations.add(const OpenPdfRequested()),
      ),
      (
        Icons.file_upload_rounded,
        'Import',
        palette.blue,
        () => operations.add(const ImportRequested()),
      ),
      (
        Icons.document_scanner_rounded,
        'Scan',
        palette.teal,
        busy ? null : () => capture.add(const CaptureScanRequested()),
      ),
      (
        Icons.picture_as_pdf_rounded,
        'Create PDF',
        palette.violet,
        busy
            ? null
            : () => capture.add(
                const CapturePickRequested(PageWorkflow.imagesToPdf),
              ),
      ),
      (
        Icons.folder_open_rounded,
        'Browse',
        palette.amber,
        () => context.go(AppRoutes.files),
      ),
      (
        Icons.lock_rounded,
        'Vault',
        palette.green,
        () => context.push(AppRoutes.vault),
      ),
    ];
    // Two rows of three keep labels readable on narrow phones.
    const perRow = 3;
    const gap = AppSpacing.md;
    return Column(
      children: [
        for (var start = 0; start < actions.length; start += perRow) ...[
          if (start > 0) const SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, (icon, label, accent, onPressed))
                    in actions.skip(start).take(perRow).indexed) ...[
                  if (i > 0) const SizedBox(width: gap),
                  Expanded(
                    child: HomeQuickActionTile(
                      icon: icon,
                      label: label,
                      accent: accent,
                      onPressed: onPressed,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
