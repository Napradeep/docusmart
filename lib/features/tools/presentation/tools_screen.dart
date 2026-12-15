import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ads/ad_service.dart';
import '../../../core/routing/app_routes.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/banner_ad_slot.dart';
import '../../../shared/widgets/motion.dart';
import '../../pdf_tools/domain/pdf_tool_models.dart';
import '../../scanner/domain/page_models.dart';
import '../../scanner/presentation/bloc/page_capture_bloc.dart';
import '../../scanner/presentation/widgets/page_capture_listener.dart';

/// Tools tab: Images to PDF, OCR and Backup (the v1 tools). Expects a
/// [PageCaptureBloc] above it.
class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key});

  Future<void> _startOcr(BuildContext context) async {
    final bloc = context.read<PageCaptureBloc>();
    final fromCamera = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Scan with camera'),
              onTap: () => Navigator.of(context).pop(true),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose images'),
              onTap: () => Navigator.of(context).pop(false),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
    if (fromCamera == null) return;
    bloc.add(
      fromCamera
          ? const CaptureScanRequested(PageWorkflow.ocr)
          : const CapturePickRequested(PageWorkflow.ocr),
    );
  }

  @override
  Widget build(BuildContext context) {
    final capture = context.watch<PageCaptureBloc>().state;
    final busy = capture.status == PageCaptureStatus.busy;
    return PageCaptureListener(
      child: Scaffold(
        appBar: AppBar(title: const Text('Tools')),
        bottomNavigationBar: const BannerAdSlot(placement: AdPlacement.tools),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            const _Section('PDF tools'),
            const FadeSlideIn(child: _PdfToolGrid()),
            const _Section('Create & recognise'),
            _ToolTile(
              index: 1,
              accent: context.palette.violet,
              icon: Icons.picture_as_pdf_rounded,
              title: 'Images to PDF',
              subtitle:
                  'Pick photos, arrange and adjust them, save as one PDF.',
              busy: busy && capture.workflow == PageWorkflow.imagesToPdf,
              onTap: busy
                  ? null
                  : () => context.read<PageCaptureBloc>().add(
                      const CapturePickRequested(PageWorkflow.imagesToPdf),
                    ),
            ),
            const SizedBox(height: AppSpacing.md),
            _ToolTile(
              index: 2,
              accent: context.palette.teal,
              icon: Icons.text_snippet_rounded,
              title: 'Text recognition (OCR)',
              subtitle:
                  'Get editable text from photos and scans, in English or '
                  'Tamil.',
              busy: busy && capture.workflow == PageWorkflow.ocr,
              onTap: busy ? null : () => _startOcr(context),
            ),
            const _Section('Your data'),
            _ToolTile(
              index: 3,
              accent: context.palette.blue,
              icon: Icons.backup_rounded,
              title: 'Backup & restore',
              subtitle:
                  'Save everything to one file you keep, or restore from one.',
              busy: false,
              onTap: () => context.push(AppRoutes.backup),
            ),
            const SizedBox(height: AppSpacing.md),
            _ToolTile(
              index: 4,
              accent: context.palette.amber,
              icon: Icons.pie_chart_rounded,
              title: 'Storage',
              subtitle: 'Phone storage and what DocuSmart keeps.',
              busy: false,
              onTap: () => context.push(AppRoutes.storage),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      child: Text(
        title.toUpperCase(),
        style: context.textTheme.labelMedium?.copyWith(
          color: context.colors.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}

/// The PDF page tools, two per row.
class _PdfToolGrid extends StatelessWidget {
  const _PdfToolGrid();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tools = [
      (PdfTool.merge, Icons.merge_rounded, palette.red),
      (PdfTool.split, Icons.call_split_rounded, palette.blue),
      (PdfTool.organize, Icons.view_agenda_rounded, palette.violet),
      (PdfTool.toImages, Icons.image_rounded, palette.teal),
      (PdfTool.unlock, Icons.lock_open_rounded, palette.green),
      (PdfTool.watermark, Icons.branding_watermark_rounded, palette.blue),
      (PdfTool.pageNumbers, Icons.format_list_numbered_rounded, palette.amber),
      (PdfTool.sign, Icons.draw_rounded, palette.violet),
      (PdfTool.edit, Icons.edit_document, palette.red),
      (PdfTool.compress, Icons.compress_rounded, palette.teal),
      (PdfTool.toWord, Icons.description_rounded, palette.blue),
      (PdfTool.toExcel, Icons.table_chart_rounded, palette.green),
      (PdfTool.fromWord, Icons.picture_as_pdf_rounded, palette.red),
      (PdfTool.keyPoints, Icons.auto_awesome_rounded, palette.amber),
      (PdfTool.ask, Icons.question_answer_rounded, palette.green),
    ];
    const gap = AppSpacing.md;
    return Column(
      children: [
        for (var start = 0; start < tools.length; start += 2) ...[
          if (start > 0) const SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = start; i < start + 2; i++) ...[
                  if (i > start) const SizedBox(width: gap),
                  Expanded(
                    child: i < tools.length
                        ? _GridTool(
                            tool: tools[i].$1,
                            icon: tools[i].$2,
                            accent: tools[i].$3,
                          )
                        : const SizedBox.shrink(),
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

class _GridTool extends StatelessWidget {
  const _GridTool({
    required this.tool,
    required this.icon,
    required this.accent,
  });

  final PdfTool tool;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      child: Card(
        child: InkWell(
          onTap: () => context.push(AppRoutes.pdfTool(tool.slug)),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: context.palette.tint(
                      accent,
                      context.theme.brightness,
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(icon, color: accent),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(tool.title, style: context.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  tool.description,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    required this.index,
    required this.accent,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.busy,
    required this.onTap,
  });

  final int index;
  final Color accent;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FadeSlideIn(
      index: index,
      child: PressableScale(
        enabled: onTap != null,
        pressedScale: 0.97,
        child: Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: context.palette.tint(accent, context.theme.brightness),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Icon(icon, color: accent),
            ),
            title: Text(title, style: context.textTheme.titleMedium),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(subtitle),
            ),
            trailing: AnimatedSwitcher(
              duration: AppMotion.medium,
              child: busy
                  ? const SizedBox.square(
                      key: ValueKey('busy'),
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      Icons.chevron_right_rounded,
                      key: ValueKey('idle'),
                    ),
            ),
            onTap: onTap,
          ),
        ),
      ),
    );
  }
}
