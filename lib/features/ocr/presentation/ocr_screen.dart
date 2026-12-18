import 'package:flutter/material.dart';

import 'widgets/ocr_setup_view.dart';
import 'widgets/ocr_progress_view.dart';
import 'widgets/ocr_result_view.dart';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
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
              OcrStatus.idle => OcrSetupView(state: state),
              OcrStatus.recognizing => OcrProgressView(state: state),
              OcrStatus.ready ||
              OcrStatus.saving ||
              OcrStatus.exporting => OcrResultView(state: state),
            },
          ),
        );
      },
    );
  }
}
