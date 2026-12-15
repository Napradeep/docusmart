import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/file_name_utils.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/ocr_models.dart';
import 'bloc/ocr_bloc.dart';

/// Recognises text in captured images or a library document, then lets the
/// user edit, copy, save and export it. Expects an [OcrBloc] above it.
class OcrScreen extends StatefulWidget {
  const OcrScreen({super.key});

  @override
  State<OcrScreen> createState() => _OcrScreenState();
}

enum _MenuAction { exportTxt, exportPdf, recognizeAgain }

class _OcrScreenState extends State<OcrScreen> {
  bool _leaving = false;

  OcrBloc get _bloc => context.read<OcrBloc>();

  Future<void> _confirmLeave() async {
    final state = _bloc.state;
    final recognizing = state.status == OcrStatus.recognizing;
    final leave = await showConfirmDialog(
      context,
      title: recognizing ? 'Stop text recognition?' : 'Discard the text?',
      message: recognizing
          ? 'The pages recognised so far will be lost.'
          : state.isDocument
          ? 'Your text has not been saved to the document or exported.'
          : 'The text has not been exported and will be lost.',
      confirmLabel: recognizing ? 'Stop' : 'Discard',
      destructive: true,
    );
    if (!leave || !mounted) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop();
    });
  }

  Future<void> _copy() async {
    final text = ocrPlainText(_bloc.state.pages);
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) context.showMessage('Text copied.');
  }

  Future<void> _export(OcrExportFormat format) async {
    final state = _bloc.state;
    final base = state.documentName == null
        ? 'Recognised text'
        : '${FileNameUtils.baseNameOf(state.documentName!)} - text';
    final name = await showTextInputDialog(
      context,
      title: 'Export as ${format.label}',
      label: 'File name',
      confirmLabel: 'Export',
      initialValue: base,
      suffixText: '.${format.name}',
    );
    if (name == null || !mounted) return;
    _bloc.add(OcrExportRequested(name: name, format: format));
  }

  void _onMenu(_MenuAction action) {
    switch (action) {
      case _MenuAction.exportTxt:
        _export(OcrExportFormat.txt);
      case _MenuAction.exportPdf:
        _export(OcrExportFormat.pdf);
      case _MenuAction.recognizeAgain:
        _bloc.add(const OcrRecognizeRequested());
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<OcrBloc, OcrState>(
      listenWhen: (previous, current) =>
          previous.message != current.message ||
          previous.exportedDocumentId != current.exportedDocumentId,
      listener: (context, state) {
        final message = state.message;
        if (message != null) {
          context.showMessage(message.text, isError: message.isError);
        }
        final exported = state.exportedDocumentId;
        if (exported != null) {
          context.push(AppRoutes.viewer(exported));
        }
      },
      builder: (context, state) {
        final canLeave =
            _leaving ||
            (!state.hasUnsavedText && state.status != OcrStatus.recognizing);
        final ready = state.status == OcrStatus.ready && state.hasText;
        return PopScope(
          canPop: canLeave,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmLeave();
          },
          child: Scaffold(
            appBar: AppBar(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Recognise text'),
                  if (state.documentName != null)
                    Text(
                      state.documentName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              actions: [
                if (ready) ...[
                  IconButton(
                    tooltip: 'Copy text',
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: _copy,
                  ),
                  if (state.isDocument)
                    IconButton(
                      tooltip: 'Save text',
                      icon: const Icon(Icons.save_outlined),
                      onPressed: () => _bloc.add(const OcrSaveRequested()),
                    ),
                  PopupMenuButton<_MenuAction>(
                    tooltip: 'More',
                    onSelected: _onMenu,
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: _MenuAction.exportTxt,
                        child: Text('Export as TXT'),
                      ),
                      PopupMenuItem(
                        value: _MenuAction.exportPdf,
                        child: Text('Export as PDF'),
                      ),
                      PopupMenuItem(
                        value: _MenuAction.recognizeAgain,
                        child: Text('Recognise again'),
                      ),
                    ],
                  ),
                ],
              ],
              bottom:
                  state.status == OcrStatus.saving ||
                      state.status == OcrStatus.exporting
                  ? const PreferredSize(
                      preferredSize: Size.fromHeight(4),
                      child: LinearProgressIndicator(),
                    )
                  : null,
            ),
            body: switch (state.status) {
              OcrStatus.loading => const LoadingView(),
              OcrStatus.loadFailed => ErrorStateView(
                message: state.loadFailure?.message ?? 'Please try again.',
                onRetry: () => _bloc.add(const OcrStarted()),
              ),
              OcrStatus.idle => _SetupView(state: state),
              OcrStatus.recognizing => _ProgressView(state: state),
              OcrStatus.ready ||
              OcrStatus.saving ||
              OcrStatus.exporting => _ResultView(state: state),
            },
          ),
        );
      },
    );
  }
}

/// Language choice, accuracy note and the start button.
class _SetupView extends StatelessWidget {
  const _SetupView({required this.state});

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
        _LanguageSelector(language: state.language),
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
        const _AccuracyNote(),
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

class _LanguageSelector extends StatelessWidget {
  const _LanguageSelector({required this.language});

  final OcrLanguage language;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<OcrLanguage>(
      showSelectedIcon: false,
      segments: [
        for (final l in OcrLanguage.values)
          ButtonSegment(value: l, label: Text(l.label)),
      ],
      selected: {language},
      onSelectionChanged: (selection) =>
          context.read<OcrBloc>().add(OcrLanguageChanged(selection.first)),
    );
  }
}

class _AccuracyNote extends StatelessWidget {
  const _AccuracyNote();

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: context.colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, color: context.colors.primary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                'Accuracy depends on image quality. Sharp, well-lit, '
                'straight pages work best; check the text before you use '
                'it. Tamil takes longer than English. Everything runs on '
                'this device.',
                style: context.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressView extends StatelessWidget {
  const _ProgressView({required this.state});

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

class _ResultView extends StatelessWidget {
  const _ResultView({required this.state});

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
        if (!state.hasText) _LanguageSelector(language: state.language),
        if (state.hasText)
          for (final page in state.pages)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: _PageTextCard(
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

/// Editable text of one page. Keeps its own controller so typing does not
/// move the cursor; outside changes (recognising again) replace the text.
class _PageTextCard extends StatefulWidget {
  const _PageTextCard({
    super.key,
    required this.page,
    required this.enabled,
    required this.showNumber,
  });

  final OcrPage page;
  final bool enabled;
  final bool showNumber;

  @override
  State<_PageTextCard> createState() => _PageTextCardState();
}

class _PageTextCardState extends State<_PageTextCard> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.page.text,
  );

  @override
  void didUpdateWidget(covariant _PageTextCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page.text != _controller.text) {
      _controller.text = widget.page.text;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showNumber)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text(
              'Page ${widget.page.pageNumber}',
              style: context.textTheme.labelLarge,
            ),
          ),
        TextField(
          controller: _controller,
          enabled: widget.enabled,
          maxLines: null,
          minLines: 3,
          keyboardType: TextInputType.multiline,
          style: const TextStyle(fontFamilyFallback: ['NotoSansTamil']),
          decoration: InputDecoration(
            hintText: 'No text on this page',
            semanticCounterText: 'Page ${widget.page.pageNumber}',
          ),
          onChanged: (text) => context.read<OcrBloc>().add(
            OcrPageEdited(widget.page.pageNumber, text),
          ),
        ),
      ],
    );
  }
}
